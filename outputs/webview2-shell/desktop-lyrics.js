(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const web = window.chrome?.webview;
  const send = command => web?.postMessage({ command });
  const post = payload => web?.postMessage(payload);

  let lines = [];
  let config = {};
  let base = 0;
  let received = performance.now();
  let paused = true;
  let rate = 1;
  let lastHostTime = NaN;
  let lastHostPaused = true;
  let lastHostRate = 1;
  let visualTime = NaN;
  let lastFrame = 0;
  let index = -2;
  let currentLine = null;
  let segments = [];
  let targetEnergy = 0;
  let energy = 0;
  let fontPath = '';
  let fontGeneration = 0;
  let hintWanted = true;
  let clickThroughWanted = false;
  let accentColor = '#ee466c';
  let endColor = '#b57cff';
  let accentRgb = [238, 70, 108, 1];
  let endRgb = [181, 124, 255, 1];

  document.querySelectorAll('[data-command]').forEach(b => {
    b.onclick = () => send(b.dataset.command);
  });
  document.documentElement.addEventListener('mouseenter', () => document.body.classList.add('hovered'));
  document.documentElement.addEventListener('mouseleave', () => document.body.classList.remove('hovered'));
  window.addEventListener('blur', () => document.body.classList.remove('hovered'));
  document.body.onpointerdown = e => {
    if (e.button === 0 && !e.target.closest('button,nav,#style-panel') && !document.body.classList.contains('locked')) {
      e.preventDefault();
      send('drag');
    }
  };
  $('stage').ondblclick = e => {
    if (document.body.classList.contains('locked')) {
      e.preventDefault();
      send('unlock');
    }
  };

  function parseColor(raw, fallback) {
    if (!raw || typeof raw !== 'string') return fallback;
    const s = raw.trim();
    const hex = /^#([0-9a-f]+)$/i.exec(s);
    if (hex) {
      const h = hex[1];
      if (h.length === 3) {
        return [parseInt(h[0] + h[0], 16), parseInt(h[1] + h[1], 16), parseInt(h[2] + h[2], 16), 1];
      }
      if (h.length === 6) {
        return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16), 1];
      }
      if (h.length === 8) {
        return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16), parseInt(h.slice(6, 8), 16) / 255];
      }
    }
    const rgb = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)$/i.exec(s);
    if (rgb) {
      return [Number(rgb[1]), Number(rgb[2]), Number(rgb[3]), rgb[4] !== undefined ? Number(rgb[4]) : 1];
    }
    return fallback;
  }

  function mixRgba(a, b, t) {
    const k = Math.max(0, Math.min(1, t));
    const r = Math.round(a[0] + (b[0] - a[0]) * k);
    const g = Math.round(a[1] + (b[1] - a[1]) * k);
    const bl = Math.round(a[2] + (b[2] - a[2]) * k);
    const al = a[3] + (b[3] - a[3]) * k;
    return al >= 0.999 ? `rgb(${r},${g},${bl})` : `rgba(${r},${g},${bl},${al.toFixed(3)})`;
  }

  function settings(s) {
    config = s;
    const style = document.documentElement.style;
    const p = s.palette || {};
    const gradient = s.DesktopLyricColorMode !== 'Solid';
    accentColor = s.DesktopLyricColorMode === 'Theme'
      ? (p.accent || '#ee466c')
      : (gradient ? s.DesktopLyricGradientStart : s.DesktopLyricPlayedColor);
    endColor = s.DesktopLyricColorMode === 'Theme'
      ? (p['accent-strong'] || p.accent || '#ee466c')
      : (gradient ? s.DesktopLyricGradientEnd : s.DesktopLyricPlayedColor);
    style.setProperty('--accent', accentColor);
    style.setProperty('--end', endColor);
    for (const [k, v] of Object.entries({
      '--idle': s.DesktopLyricUnplayedColor,
      '--stroke': s.DesktopLyricOutlineColor,
      '--outline': s.DesktopLyricOutlineWidth + 'px',
      '--shadow': (s.DesktopLyricShadowStrength * 3) + 'px',
      '--size': s.DesktopLyricFontSize + 'px',
      '--secondary': s.DesktopLyricSecondaryFontSize + 'px',
      '--gap': s.DesktopLyricLineSpacing + 'px',
      '--scale': s.DesktopLyricScale / 100
    })) {
      style.setProperty(k, v);
    }
    // 极客界面：等宽字 + 磷光双色（已唱满色、未唱暗一档），和旧原生歌词窗一致。
    if (s.geek && s.phosphor) {
      accentColor = s.phosphor;
      endColor = s.phosphor;
      style.setProperty('--accent', s.phosphor);
      style.setProperty('--end', s.phosphor);
      style.setProperty('--idle', s.phosphor + '8c');
    }
    accentRgb = parseColor(accentColor, [238, 70, 108, 1]);
    endRgb = parseColor(endColor, accentRgb);

    document.body.style.opacity = s.DesktopLyricOpacity / 100;
    document.body.classList.toggle('vertical', s.DesktopLyricDirection === 'Vertical');
    document.body.classList.toggle('locked', s.locked);
    $('stage').style.background = s.DesktopLyricShowBackgroundBar ? argb(s.DesktopLyricBackgroundColor) : 'transparent';
    $('stage').style.borderRadius = '12px';
    $('stage').style.textAlign = (s.DesktopLyricAlign || 'Center').toLowerCase();
    $('stage').style.fontFamily = JSON.stringify(s.DesktopLyricFontFamily) + ',sans-serif';
    if (s.DesktopLyricFontFile !== fontPath) {
      fontPath = s.DesktopLyricFontFile;
      loadFont(fontPath);
    } else if (fontPath && document.fonts.check('16px CelesteLyricUser')) {
      $('stage').style.fontFamily = 'CelesteLyricUser,' + JSON.stringify(s.DesktopLyricFontFamily) + ',sans-serif';
    }
    if (s.geek && !s.DesktopLyricFontFile) {
      $('stage').style.fontFamily = 'Consolas,"Cascadia Mono",monospace';
    }
    hintWanted = s.DesktopLyricShowUnlockWhenLocked !== false;
    clickThroughWanted = !!s.clickThrough;
    applyLock(!!s.locked);
    index = -2;
    currentLine = null;
  }

  // 锁定 + 鼠标穿透时页面收不到任何输入，宿主靠这条消息知道"解锁按钮在屏幕上的哪块区域"。
  function applyLock(locked) {
    document.body.classList.toggle('locked', locked);
    document.body.classList.toggle('click-through', locked && clickThroughWanted);
    if (locked && clickThroughWanted) document.body.classList.remove('hovered');
    $('unlock').classList.toggle('hint', locked && hintWanted);
    requestAnimationFrame(reportHint);
  }

  function reportHint() {
    const chip = $('unlock');
    if (!chip) return;
    if (!chip.classList.contains('hint')) {
      post({ command: 'hintRect', x: 0, y: 0, w: 0, h: 0 });
      return;
    }
    const r = chip.getBoundingClientRect();
    post({ command: 'hintRect', x: r.x, y: r.y, w: r.width, h: r.height });
  }

  function argb(c) {
    if (/^#[0-9a-f]{8}$/i.test(c)) return '#' + c.slice(3) + c.slice(1, 3);
    return c;
  }

  async function loadFont(path) {
    const generation = ++fontGeneration;
    $('font-status').textContent = '';
    if (!path) return;
    try {
      const font = new FontFace('CelesteLyricUser', 'url("https://celeste-lyric-font.internal/font?v=' + generation + '")');
      await font.load();
      if (generation !== fontGeneration) return;
      document.fonts.add(font);
      $('stage').style.fontFamily = 'CelesteLyricUser,sans-serif';
    } catch {
      if (generation === fontGeneration) $('font-status').textContent = '字体加载失败，已使用系统字体';
    }
  }

  function buildSegments(line, lineEnd) {
    const text = line?.text || '暂无歌词';
    const chars = line?.chars;
    const container = $('current');
    container.replaceChildren();
    segments = [];

    // 逐字/逐音节时间戳：合并同一时间戳的相邻字符，平滑扫过每个音节。
    if (Array.isArray(chars) && chars.length === text.length && text.length > 0) {
      const total = text.length;
      const groups = [];
      let i = 0;
      while (i < total) {
        const startT = Number(chars[i]) || line.t;
        let j = i + 1;
        while (j < total && Math.abs((Number(chars[j]) || line.t) - startT) < 0.001) {
          j++;
        }
        groups.push({ text: text.slice(i, j), start: startT, pos0: i / total, pos1: j / total });
        i = j;
      }
      for (let g = 0; g < groups.length; g++) {
        const item = groups[g];
        const nextStart = g + 1 < groups.length ? groups[g + 1].start : lineEnd;
        const endT = Math.max(item.start + 0.04, nextStart);
        const span = document.createElement('span');
        span.textContent = item.text;
        span.style.setProperty('--seg-start', mixRgba(accentRgb, endRgb, item.pos0));
        container.append(span);
        segments.push({ span, start: item.start, end: endT, pos0: item.pos0, pos1: item.pos1, feather: 12 });
      }
      return;
    }

    const span = document.createElement('span');
    span.textContent = text;
    span.style.setProperty('--seg-start', mixRgba(accentRgb, endRgb, 0));
    container.append(span);
    segments.push({ span, start: line ? line.t : 0, end: lineEnd, pos0: 0, pos1: 1, feather: 2.4 });
  }

  function applySegmentFill(seg, fill) {
    const clamped = Math.max(0, Math.min(1, fill));
    let m0 = 0;
    let m1 = 0;
    if (clamped >= 1) {
      m0 = 100;
      m1 = 100;
    } else if (clamped > 0) {
      const f = seg.feather;
      const p = clamped * (100 + 2 * f) - f;
      m0 = Math.max(0, Math.min(100, p - f));
      m1 = Math.max(0, Math.min(100, p + f));
    }
    const linePos = seg.pos0 + (seg.pos1 - seg.pos0) * (m0 / 100);
    seg.span.style.setProperty('--m0', m0.toFixed(3) + '%');
    seg.span.style.setProperty('--m1', m1.toFixed(3) + '%');
    seg.span.style.setProperty('--seg-mid', mixRgba(accentRgb, endRgb, linePos));
  }

  function handleClock(m) {
    const now = performance.now();
    const nextPaused = !!m.paused;
    const nextRate = m.rate || 1;
    const nextTime = Number(m.time) || 0;
    const wasPaused = lastHostPaused;
    const timeChanged = !Number.isFinite(lastHostTime) || Math.abs(nextTime - lastHostTime) > 0.0005;
    const rateChanged = Math.abs(nextRate - lastHostRate) > 0.0005;

    paused = nextPaused;
    rate = nextRate;

    // 音频引擎约每 250ms 更新一次 Position，宿主 100ms 轮询会重复送出同一个旧时间，
    // 跨线程推送偶尔还会乱序到达比刚才略小几十~两百毫秒的旧刻度。
    // 播放中忽略重复刻度与小幅倒序抖动，只在真实推进、暂停/恢复、变速或大幅跳转(>0.45s)时更新锚点。
    const isSmallOutOfOrderBackstep = !nextPaused && !wasPaused && Number.isFinite(lastHostTime)
      && nextTime < lastHostTime && (lastHostTime - nextTime) < 0.45;
    if (!isSmallOutOfOrderBackstep && (nextPaused || wasPaused || timeChanged || rateChanged)) {
      base = nextTime;
      received = now;
      lastHostTime = nextTime;
      lastHostRate = nextRate;
    }
    lastHostPaused = nextPaused;

    const play = document.querySelector('[data-command="play"]');
    if (play) {
      play.setAttribute('aria-label', paused ? '播放' : '暂停');
      play.title = paused ? '播放' : '暂停';
      play.querySelector('svg').innerHTML = paused
        ? '<path d="m8 5 11 7-11 7Z"/>'
        : '<path d="M8 5v14M16 5v14"/>';
    }
  }

  web?.addEventListener('message', e => {
    const m = e.data;
    if (!m) return;
    if (m.kind === 'lyrics') {
      lines = m.lines || [];
      index = -2;
      currentLine = null;
      visualTime = NaN;
      lastHostTime = NaN;
    }
    if (m.kind === 'settings') settings(m);
    if (m.kind === 'lock') {
      if (typeof m.clickThrough === 'boolean') clickThroughWanted = m.clickThrough;
      applyLock(!!m.locked);
    }
    if (m.kind === 'hover') document.body.classList.toggle('hovered', !!m.active);
    if (m.kind === 'resize') requestAnimationFrame(reportHint);
    if (m.kind === 'clock') handleClock(m);
    if (m.kind === 'energy') targetEnergy = Math.max(0, Math.min(1, m.value || 0));
  });

  function advanceVisualTime(now) {
    const elapsed = Math.max(0, (now - received) / 1000);
    const hostTime = base + (paused ? 0 : Math.min(1.0, elapsed) * rate);

    if (!Number.isFinite(visualTime) || paused || Math.abs(hostTime - visualTime) > 0.45) {
      visualTime = hostTime;
      lastFrame = now;
      return visualTime;
    }

    const dt = lastFrame > 0 ? Math.min(0.1, Math.max(0, (now - lastFrame) / 1000)) : 0;
    lastFrame = now;
    const err = hostTime - visualTime;
    if (err >= 0) {
      // 略落后宿主时平滑追平，不瞬间跳变。
      visualTime += dt * rate + err * Math.min(1, dt * 8);
    } else {
      // 略超前宿主（等待下一次引擎缓冲刻度）时只轻微减速等待，绝不倒退跳动。
      const slow = Math.max(0.35, 1 + err * 2.2);
      visualTime += dt * rate * slow;
    }
    return visualTime;
  }

  function frame(now) {
    const smoothNow = advanceVisualTime(now);
    const time = smoothNow - (config.LyricOffsetMs || 0) / 1000;

    let active = -1;
    for (let i = 0; i < lines.length; i++) {
      if (!lines[i].tr && lines[i].t <= time) active = i;
    }
    const line = lines[active] || lines.find(l => !l.tr);
    const next = line ? lines.slice(Math.max(0, active + 1)).find(l => !l.tr && l.t > line.t) : null;
    const end = line ? (next?.t || line.t + 8) : 0;

    if (active !== index) {
      index = active;
      if (line !== currentLine) {
        currentLine = line;
        buildSegments(line, end);
      }
      const normal = lines.filter(l => !l.tr);
      const n = normal.indexOf(line);
      $('before').textContent = config.DesktopLyricVisibleLines >= 3 ? (normal[n - 1]?.text || '') : '';
      $('after').textContent = config.DesktopLyricVisibleLines >= 2 ? (normal[n + 1]?.text || '') : '';
      $('romanization').textContent = config.DesktopLyricShowRomanization === false ? '' : (line?.romanization || '');
      $('translation').textContent = config.DesktopLyricHideTranslation ? '' : (lines[active + 1]?.tr ? lines[active + 1].text : '');
    }

    if (line) {
      for (const seg of segments) {
        const fill = !config.LyricKaraokeStyle
          ? 1
          : Math.max(0, Math.min(1, (time - seg.start) / Math.max(0.001, seg.end - seg.start)));
        applySegmentFill(seg, fill);
      }
    }

    energy += (targetEnergy - energy) * 0.12;
    document.documentElement.style.setProperty('--energy', config.DesktopLyricMusicReactive ? energy : 0);
    requestAnimationFrame(frame);
  }

  requestAnimationFrame(frame);
  send('ready');
})();
