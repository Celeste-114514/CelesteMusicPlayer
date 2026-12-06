// 三层唱片室主控制器与 Rhine 风格悬浮 HUD（全画幅 3D 舞台 + 双主题 + 完整播控）
import { createScene } from './rhine-scene.js';
import { sortAlbums } from './shell-data.js';

const pad2 = n => String(Math.max(0, Math.trunc(n))).padStart(2, '0');
const clamp = (v, min, max) => Math.max(min, Math.min(max, v));
const sameId = (a, b) => a != null && b != null && String(a) === String(b);

function formatClock(sec) {
  const s = Math.max(0, Math.floor(Number(sec) || 0));
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${pad2(m)}:${pad2(r)}`;
}

function formatTotalDur(sec) {
  const s = Math.max(0, Math.floor(Number(sec) || 0));
  if (!s) return '';
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${m} 分 ${pad2(r)} 秒`;
}

// 严格遵守规范：所有图标复用 index.html 内的 SVG symbol，绝不用字符冒充图标
function svgIcon(name, extraClass = '') {
  return `<svg class="rr-icon ${extraClass}" aria-hidden="true" focusable="false"><use href="#i-${name}"></use></svg>`;
}

export function startRoom(initialData, options = {}) {
  let artists = initialData.artists || [];
  let theme = options.initialTheme === 'light' ? 'light' : 'dark';
  let followHostTheme = true;

  const opener = document.activeElement;

  // ---- 挂载根容器，并保留原生标题栏可操作 ----
  const root = document.createElement('section');
  root.className = 'rr-root rr-rhine';
  root.dataset.theme = theme;
  root.dataset.layer = '1';
  root.setAttribute('role', 'region');
  root.setAttribute('aria-label', '三层唱片室');
  root.tabIndex = -1;

  root.innerHTML = `
    <div class="rr-stage" aria-label="三维唱片室舞台">
      <p class="rr-render-fallback" hidden>三维渲染暂不可用，可使用下方列表与检索继续浏览与播放。</p>
    </div>
    <div class="rr-scrim" aria-hidden="true"></div>
    <svg class="rr-leader-svg" aria-hidden="true">
      <polyline class="rr-leader-path" points=""></polyline>
      <rect class="rr-leader-dot" x="-20" y="-20" width="6" height="6"></rect>
    </svg>

    <div class="rr-hud">
      <header class="rr-topbar">
        <div class="rr-brand-group">
          <div class="rr-brand">
            <strong>CELESTE</strong>
            <span class="rr-brand-sep" aria-hidden="true"></span>
            <span class="rr-brand-cn">唱片室</span>
            <span class="rr-brand-en">RECORD ROOM</span>
          </div>
          <nav class="rr-crumb" aria-label="唱片室层级"></nav>
        </div>
        <div class="rr-top-tools">
          <button type="button" class="rr-tool-btn" data-act="search" title="检索艺术家 (/)">
            ${svgIcon('search')}
            <span>检索</span>
            <kbd>/</kbd>
          </button>
          <span class="rr-vdiv" aria-hidden="true"></span>
          <div class="rr-theme-switch" role="group" aria-label="明暗风格切换">
            <button type="button" class="rr-theme-btn" data-theme-choice="dark">暗夜</button>
            <button type="button" class="rr-theme-btn" data-theme-choice="light">日间</button>
          </div>
          <span class="rr-vdiv" aria-hidden="true"></span>
          <button type="button" class="rr-tool-btn rr-exit-btn" data-act="exit" title="退出唱片室">
            ${svgIcon('close')}
            <span>退出</span>
          </button>
        </div>
      </header>

      <aside class="rr-az-rail" aria-label="艺术家首字母快跳"></aside>

      <div class="rr-sort-bar" aria-label="专辑排序" hidden>
        <span class="rr-sort-label">SORT / 排序</span>
        <button type="button" class="rr-sort-btn" data-sort="year">
          <span>发行年份</span>${svgIcon('sort-asc', 'rr-sort-ic')}
        </button>
        <button type="button" class="rr-sort-btn" data-sort="title">
          <span>专辑名称</span>${svgIcon('sort-none', 'rr-sort-ic')}
        </button>
        <button type="button" class="rr-sort-btn" data-sort="tracks">
          <span>曲目数</span>${svgIcon('sort-none', 'rr-sort-ic')}
        </button>
        <span class="rr-sort-tip">单击只预览，不切歌</span>
      </div>

      <aside class="rr-focus-panel">
        <p class="rr-kicker"><span class="rr-kicker-bar" aria-hidden="true"></span><span class="rr-kicker-text"></span></p>
        <h1 class="rr-focus-title">—</h1>
        <p class="rr-focus-meta"></p>

        <div class="rr-rule-row">
          <span class="rr-rule-sq" aria-hidden="true"></span>
          <span class="rr-rule-line" aria-hidden="true"></span>
          <span class="rr-rule-tag"></span>
        </div>

        <div class="rr-cta-row">
          <button type="button" class="rr-cta" data-act="primary">
            <span class="rr-cta-label">打开抽屉</span>
            ${svgIcon('chevron', 'rr-flip-x')}
          </button>
          <span class="rr-shortcut-hint"></span>
        </div>

        <div class="rr-counter-row">
          <div class="rr-counter" aria-live="polite">
            <strong class="rr-counter-now">01</strong>
            <span class="rr-counter-total">/ 01</span>
          </div>
          <div class="rr-ticks" role="tablist" aria-label="快速定位刻度"></div>
        </div>
      </aside>

      <section class="rr-track-panel" aria-label="专辑曲目表" hidden>
        <div class="rr-track-head">
          <div class="rr-track-head-copy">
            <span class="rr-track-kicker">OPTICAL DISC TRACKLIST</span>
            <strong class="rr-track-album">—</strong>
          </div>
          <span class="rr-track-count"></span>
        </div>
        <div class="rr-track-scroll" role="list"></div>
        <div class="rr-track-foot">
          <span class="rr-track-status" role="status"></span>
          <button type="button" class="rr-tool-btn" data-act="backToAlbums">
            ${svgIcon('chevron')}
            <span>返回专辑架</span>
            <kbd>ESC</kbd>
          </button>
        </div>
      </section>

      <footer class="rr-transport-bar" aria-label="唱片室播放控制">
        <div class="rr-progress-rail" role="slider" aria-label="播放进度" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0" tabindex="0">
          <div class="rr-progress-fill"></div>
        </div>

        <button type="button" class="rr-now-badge" data-act="gotoDeck" title="前往立式 CD 机">
          <span class="rr-now-thumb">
            <img class="rr-now-cover" alt="" hidden />
            <span class="rr-now-disc-icon">${svgIcon('disc')}</span>
          </span>
          <span class="rr-now-text">
            <strong class="rr-now-title">CD 机待命</strong>
            <small class="rr-now-sub">选择一张专辑放入 CD 机开始播放</small>
          </span>
        </button>

        <div class="rr-transport-center">
          <span class="rr-time-now">00:00</span>
          <button type="button" class="rr-tbtn" data-act="previous" aria-label="上一首" title="上一首">
            ${svgIcon('next', 'rr-flip-x')}
          </button>
          <button type="button" class="rr-tbtn rr-tbtn-play" data-act="togglePlay" aria-label="播放" title="播放 / 暂停 (Space)">
            ${svgIcon('play')}
          </button>
          <button type="button" class="rr-tbtn" data-act="next" aria-label="下一首" title="下一首">
            ${svgIcon('next')}
          </button>
          <span class="rr-time-total">00:00</span>
        </div>

        <div class="rr-transport-right">
          <div class="rr-vol-wrap">
            ${svgIcon('volume', 'rr-vol-ic')}
            <div class="rr-vol-bars" role="group" aria-label="音量刻度"></div>
          </div>
          <span class="rr-deck-pill">STANDBY</span>
        </div>
      </footer>
    </div>

    <div class="rr-search-modal" role="dialog" aria-modal="true" aria-label="检索艺术家" hidden>
      <div class="rr-search-card">
        <div class="rr-search-head">
          <span>CELESTE / ARTIST ARCHIVE INDEX</span>
          <button type="button" class="rr-tool-btn" data-act="closeSearch">
            ${svgIcon('close')}
            <span>关闭</span>
          </button>
        </div>
        <div class="rr-search-input-wrap">
          ${svgIcon('search')}
          <input type="text" class="rr-search-input" placeholder="输入艺术家名称快速定位抽屉…" autocomplete="off" />
          <kbd>ESC</kbd>
        </div>
        <div class="rr-search-count"></div>
        <div class="rr-search-list" role="listbox"></div>
      </div>
    </div>
  `;

  // 隔离背景交互，但精准放行原生 .titlebar（保证窗口拖动/最小化/最大化/关闭正常）
  const inertElements = [];
  const shellEl = document.querySelector('.shell');
  for (const child of document.body.children) {
    if (['SCRIPT', 'STYLE', 'LINK'].includes(child.tagName)) continue;
    if (child.classList?.contains('window-resize-grips')) continue;
    if (child === shellEl) {
      for (const sc of shellEl.children) {
        if (sc.classList?.contains('titlebar') || sc.inert) continue;
        sc.inert = true;
        inertElements.push(sc);
      }
      continue;
    }
    if (!child.inert) {
      child.inert = true;
      inertElements.push(child);
    }
  }

  document.body.append(root);

  // 测量系统标题栏高度，让唱片室紧贴标题栏下方铺满整个客户区，彻底覆盖底部条
  function syncTopInset() {
    const titlebar = document.querySelector('.titlebar');
    const isFs = document.body.classList.contains('is-fullscreen');
    let topPx = 0;
    if (titlebar && !isFs) {
      const rect = titlebar.getBoundingClientRect();
      if (rect.height > 0 && rect.bottom > 0) topPx = Math.round(rect.bottom);
    }
    root.style.setProperty('--rr-top', `${topPx}px`);
  }
  syncTopInset();
  root.focus();

  const $ = sel => root.querySelector(sel);
  const act = name => root.querySelector(`[data-act="${name}"]`);

  const stageEl = $('.rr-stage');
  const leaderSvg = $('.rr-leader-svg');
  const leaderPath = $('.rr-leader-path');
  const leaderDot = $('.rr-leader-dot');
  const focusPanel = $('.rr-focus-panel');
  const crumbEl = $('.rr-crumb');
  const azRail = $('.rr-az-rail');
  const sortBar = $('.rr-sort-bar');
  const ticksEl = $('.rr-ticks');
  const trackPanel = $('.rr-track-panel');
  const trackScroll = $('.rr-track-scroll');
  const searchModal = $('.rr-search-modal');
  const searchInput = $('.rr-search-input');
  const searchList = $('.rr-search-list');
  const searchCount = $('.rr-search-count');
  const volBarsEl = $('.rr-vol-bars');

  // ---- 状态（浏览状态与播放状态严格正交分离） ----
  const state = {
    layer: 1,
    artistIdx: 0,
    selectedAlbumId: artists[0]?.albums[0]?.albumId || null,
    sortKey: 'year',
    sortAsc: true,
    // 播放与装载态
    loadedAlbumId: null,
    loadedArtistId: null,
    loadingDisc: false,
    awaitingPlayback: false,
    loadToken: 0,
  };

  let playback = {
    playing: false,
    trackId: null,
    title: '',
    artist: '',
    album: '',
    coverUrl: '',
    position: 0,
    duration: 0,
    volume: 65,
    volumeEnabled: true,
  };

  const past = [];
  const future = [];
  let cachedSortedKey = '';
  let cachedSortedAlbums = [];
  let lastTrackListKey = '';
  let lastTicksKey = '';
  let lastAzKey = '';

  const currentArtist = () => artists[state.artistIdx] || artists[0];

  function getSortedAlbums(artist = currentArtist()) {
    if (!artist) return [];
    const k = `${artist.artistId}|${state.sortKey}|${state.sortAsc ? 1 : 0}|${artist.albums.length}`;
    if (k !== cachedSortedKey) {
      cachedSortedKey = k;
      cachedSortedAlbums = sortAlbums(artist.albums, state.sortKey, state.sortAsc);
    }
    return cachedSortedAlbums;
  }

  function currentAlbum() {
    const list = getSortedAlbums();
    if (!list.length) return null;
    const found = list.find(a => a.albumId === state.selectedAlbumId);
    if (found) return found;
    state.selectedAlbumId = list[0].albumId;
    return list[0];
  }

  function findAlbumById(albumId) {
    if (!albumId) return null;
    for (let i = 0; i < artists.length; i++) {
      const al = artists[i].albums.find(x => x.albumId === albumId);
      if (al) return { artist: artists[i], artistIdx: i, album: al };
    }
    return null;
  }

  function findAlbumByTrackId(trackId) {
    if (trackId == null) return null;
    const tid = String(trackId);
    for (let i = 0; i < artists.length; i++) {
      const al = artists[i].albums.find(x => x.trackIds.some(id => String(id) === tid));
      if (al) return { artist: artists[i], artistIdx: i, album: al };
    }
    return null;
  }

  function isLoadedAlbumPlaying() {
    if (!playback.playing || !state.loadedAlbumId) return false;
    const loaded = findAlbumById(state.loadedAlbumId);
    if (!loaded) return false;
    return loaded.album.trackIds.some(id => sameId(id, playback.trackId));
  }

  // ---- 更新动态 SVG 1px 引线（连接 3D 聚焦物体与左下角排字） ----
  function updateLeaderLine(anchor) {
    if (!anchor || !anchor.visible || !stageEl.clientWidth) {
      leaderPath.setAttribute('points', '');
      leaderDot.setAttribute('x', '-20');
      leaderDot.setAttribute('y', '-20');
      return;
    }
    const w = root.clientWidth;
    const h = root.clientHeight;
    const targetX = clamp(anchor.nx * w, 40, w - 40);
    const targetY = clamp(anchor.ny * h, 70, h - 80);

    const cardRect = focusPanel.getBoundingClientRect();
    const rootRect = root.getBoundingClientRect();
    const startX = Math.round(cardRect.right - rootRect.left + 8);
    const startY = Math.round(cardRect.top - rootRect.top + 64);

    if (targetX < startX + 24) {
      leaderPath.setAttribute('points', '');
      leaderDot.setAttribute('x', '-20');
      leaderDot.setAttribute('y', '-20');
      return;
    }

    const elbowX = Math.round(startX + (targetX - startX) * 0.42);
    leaderPath.setAttribute('points', `${startX},${startY} ${elbowX},${startY} ${elbowX},${Math.round(targetY)} ${Math.round(targetX)},${Math.round(targetY)}`);
    leaderDot.setAttribute('x', String(Math.round(targetX) - 3));
    leaderDot.setAttribute('y', String(Math.round(targetY) - 3));
  }

  // ---- 初始化 3D 统一空间场景 ----
  let scene = null;
  try {
    scene = createScene(stageEl, artists, {
      initialTheme: theme,
      onFrameOverlay: updateLeaderLine,
    });
  } catch (err) {
    console.warn('[music-room] WebGL 不可用，降级为纯界面模式', err);
    $('.rr-render-fallback').hidden = false;
  }

  // ---- 渲染各区域 HUD ----
  function pushSceneState() {
    if (!scene) return;
    scene.setState({
      artists,
      layer: state.layer,
      artistIndex: state.artistIdx,
      sortedAlbums: getSortedAlbums(),
      selectedAlbumId: state.selectedAlbumId,
    });
  }

  function renderThemeButtons() {
    root.dataset.theme = theme;
    root.querySelectorAll('[data-theme-choice]').forEach(btn => {
      btn.setAttribute('aria-pressed', String(btn.dataset.themeChoice === theme));
    });
  }

  function applyTheme(nextMode, isManual = false) {
    const m = nextMode === 'light' ? 'light' : 'dark';
    if (isManual) followHostTheme = false;
    if (m === theme) {
      renderThemeButtons();
      return;
    }
    theme = m;
    renderThemeButtons();
    scene?.setTheme(theme);
  }

  function renderCrumbs() {
    const artist = currentArtist();
    const loadedInfo = findAlbumById(state.loadedAlbumId);
    const displayAlbum = (state.layer === 3 && loadedInfo) ? loadedInfo.album : currentAlbum();
    const steps = [
      { label: '档案柜', layer: 1 },
      ...(state.layer >= 2 && artist ? [{ label: artist.name, layer: 2 }] : []),
      ...(state.layer >= 3 && displayAlbum ? [{ label: displayAlbum.title, layer: 3 }] : []),
    ];
    crumbEl.replaceChildren();
    steps.forEach((step, idx) => {
      if (idx > 0) {
        const sep = document.createElement('span');
        sep.className = 'rr-crumb-sep';
        sep.setAttribute('aria-hidden', 'true');
        crumbEl.append(sep);
      }
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.textContent = step.label;
      btn.title = step.label;
      if (step.layer === state.layer) {
        btn.setAttribute('aria-current', 'step');
      } else {
        btn.onclick = () => transitionLayer(step.layer, false);
      }
      crumbEl.append(btn);
    });
  }

  function renderAzRail() {
    const activeInitial = currentArtist()?.initial || '#';
    const present = [];
    const seen = new Set();
    for (const a of artists) {
      if (!seen.has(a.initial)) {
        seen.add(a.initial);
        present.push(a.initial);
      }
    }
    const key = present.join('') + '|' + activeInitial;
    if (key === lastAzKey) return;
    lastAzKey = key;

    azRail.replaceChildren();
    for (const letter of present) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.textContent = letter;
      btn.setAttribute('aria-pressed', String(letter === activeInitial));
      btn.onclick = () => {
        const idx = artists.findIndex(a => a.initial === letter);
        if (idx >= 0) selectArtist(idx, false);
      };
      azRail.append(btn);
    }
  }

  function renderSortBar() {
    sortBar.hidden = state.layer !== 2;
    if (state.layer !== 2) return;
    sortBar.querySelectorAll('[data-sort]').forEach(btn => {
      const active = btn.dataset.sort === state.sortKey;
      btn.setAttribute('aria-pressed', String(active));
      const useEl = btn.querySelector('use');
      if (useEl) {
        useEl.setAttribute('href', active ? (state.sortAsc ? '#i-sort-asc' : '#i-sort-desc') : '#i-sort-none');
      }
    });
  }

  function renderTicks(currentIdx, total) {
    // 最多显示 12 个精密刻度线，多于 12 项时均匀抽样映射
    const maxTicks = Math.min(12, Math.max(1, total));
    const activeTick = total <= 1 ? 0 : Math.round((currentIdx / (total - 1)) * (maxTicks - 1));
    const key = `${state.layer}|${total}|${activeTick}`;
    if (key === lastTicksKey) return;
    lastTicksKey = key;

    ticksEl.replaceChildren();
    for (let i = 0; i < maxTicks; i++) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'rr-tick' + (i === activeTick ? ' active' : '');
      btn.setAttribute('aria-label', `跳至第 ${i + 1} 段`);
      btn.innerHTML = '<i></i>';
      btn.onclick = () => {
        if (total <= 1) return;
        const target = Math.round((i / Math.max(1, maxTicks - 1)) * (total - 1));
        if (state.layer === 1) selectArtist(target, false);
        else if (state.layer === 2) {
          const list = getSortedAlbums();
          if (list[target]) selectAlbum(list[target].albumId);
        } else if (state.layer === 3) {
          const loaded = findAlbumById(state.loadedAlbumId) || { album: currentAlbum() };
          const tr = loaded.album?.list[target];
          if (tr) playSingleTrack(tr.id, loaded.album);
        }
      };
      ticksEl.append(btn);
    }
  }

  let bumpTimer = 0;
  function renderFocusPanel(animateNumber = false) {
    const artist = currentArtist();
    const albums = getSortedAlbums();
    const album = currentAlbum();
    const loadedInfo = findAlbumById(state.loadedAlbumId);
    const deckAlbum = (state.layer === 3 && loadedInfo) ? loadedInfo.album : album;
    const deckArtist = (state.layer === 3 && loadedInfo) ? loadedInfo.artist : artist;

    let kicker = '', title = '—', meta = '', tag = '', ctaText = '', hint = '', idx = 0, total = 1;

    if (state.layer === 1 && artist) {
      kicker = 'ARTIST ARCHIVE';
      title = artist.name;
      const years = artist.albums.map(a => a.year).filter(Boolean).sort((a, b) => a - b);
      const span = years.length > 1 && years[0] !== years[years.length - 1]
        ? `${years[0]}—${years[years.length - 1]}`
        : years[0] ? String(years[0]) : '';
      meta = [`${artist.albums.length} 张专辑`, span].filter(Boolean).join(' · ');
      tag = `DRAWER #${pad2(state.artistIdx + 1)}`;
      ctaText = '打开抽屉';
      hint = '滚轮翻阅 · 单击抽出 · / 检索';
      idx = state.artistIdx;
      total = artists.length;
    } else if (state.layer === 2 && album && artist) {
      kicker = 'ALBUM EDITIONS';
      title = album.title;
      meta = [artist.name, album.year, `${album.tracks} 首`, formatTotalDur(album.dur)].filter(Boolean).join(' · ');
      tag = album.year ? `EDITION ${album.year}` : `ALBUM #${pad2(albums.findIndex(x => x.albumId === album.albumId) + 1)}`;
      ctaText = (state.loadedAlbumId === album.albumId && isLoadedAlbumPlaying()) ? '查看 CD 机' : '放入 CD 机';
      hint = '滚轮切换 · Enter 装盘 · Esc 回柜';
      idx = Math.max(0, albums.findIndex(x => x.albumId === album.albumId));
      total = albums.length;
    } else if (deckAlbum && deckArtist) {
      kicker = 'OPTICAL TRANSPORT';
      title = deckAlbum.title;
      meta = [deckArtist.name, deckAlbum.year, `${deckAlbum.tracks} 首`].filter(Boolean).join(' · ');
      tag = state.loadingDisc ? 'LOADING DISC' : isLoadedAlbumPlaying() ? 'SPINNING' : 'SEATED';
      idx = Math.max(0, deckAlbum.list.findIndex(t => sameId(t.id, playback.trackId)));
      total = Math.max(1, deckAlbum.list.length);
    }

    $('.rr-kicker-text').textContent = kicker;
    $('.rr-focus-title').textContent = title;
    $('.rr-focus-meta').textContent = meta;
    $('.rr-rule-tag').textContent = tag;
    $('.rr-cta-row').hidden = state.layer === 3;
    if (ctaText) $('.rr-cta-label').textContent = ctaText;
    $('.rr-shortcut-hint').textContent = hint;

    const nowEl = $('.rr-counter-now');
    const nextNum = pad2(idx + 1);
    if (animateNumber && nowEl.textContent !== nextNum) {
      clearTimeout(bumpTimer);
      nowEl.classList.add('is-rolling');
      bumpTimer = setTimeout(() => {
        nowEl.textContent = nextNum;
        nowEl.classList.remove('is-rolling');
      }, 95);
    } else {
      nowEl.textContent = nextNum;
    }
    $('.rr-counter-total').textContent = `/ ${pad2(total)}`;
    renderTicks(idx, total);
  }

  // 第三层右侧 Tab Mode 曲目游标尺（支持多碟 + 完整曲目 + 直点切歌）
  function renderTrackPanel() {
    trackPanel.hidden = state.layer !== 3;
    if (state.layer !== 3) return;

    const loaded = findAlbumById(state.loadedAlbumId);
    const album = loaded ? loaded.album : currentAlbum();
    if (!album) return;

    $('.rr-track-album').textContent = album.year ? `${album.title} (${album.year})` : album.title;
    $('.rr-track-count').textContent = `${album.list.length} 首曲目`;

    const statusText = state.loadingDisc
      ? '正在将光盘滑入机芯…'
      : state.awaitingPlayback
        ? '正在准备播放…'
        : isLoadedAlbumPlaying()
          ? '正在播放 · 点击任意曲目切歌'
          : '光盘已就位 · 按空格或点曲目播放';
    $('.rr-track-status').textContent = statusText;

    const listKey = `${album.albumId}|${album.list.length}`;
    if (listKey !== lastTrackListKey) {
      lastTrackListKey = listKey;
      const frag = document.createDocumentFragment();
      const discs = new Set(album.list.map(t => t.disc || 1));
      const multiDisc = discs.size > 1;
      let prevDisc = -1;

      album.list.forEach((tr, i) => {
        if (multiDisc && tr.disc !== prevDisc) {
          prevDisc = tr.disc;
          const head = document.createElement('div');
          head.className = 'rr-disc-divider';
          head.textContent = `DISC ${pad2(tr.disc)}`;
          frag.append(head);
        }
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'rr-track-row';
        btn.dataset.trackId = String(tr.id);
        btn.setAttribute('role', 'listitem');
        btn.innerHTML = `
          <span class="rr-tr-no">${pad2(i + 1)}</span>
          <span class="rr-tr-name"></span>
          <span class="rr-tr-dur">${tr.s > 0 ? formatClock(tr.s) : '—'}</span>
        `;
        btn.querySelector('.rr-tr-name').textContent = tr.t;
        btn.onclick = () => playSingleTrack(tr.id, album);
        frag.append(btn);
      });
      trackScroll.replaceChildren(frag);
    }

    // 同步当前播放高亮游标
    for (const row of trackScroll.querySelectorAll('.rr-track-row')) {
      const isCur = sameId(row.dataset.trackId, playback.trackId);
      row.classList.toggle('is-current', isCur);
      row.setAttribute('aria-current', isCur ? 'true' : 'false');
    }
  }

  // 底部常驻精密播放条（三层全程不断联）
  function renderTransportBar() {
    const loaded = findAlbumById(state.loadedAlbumId);
    const activeAlbum = loaded?.album || null;
    const activeArtist = loaded?.artist || null;

    const titleEl = $('.rr-now-title');
    const subEl = $('.rr-now-sub');
    const coverImg = $('.rr-now-cover');
    const discIcon = $('.rr-now-disc-icon');
    const pillEl = $('.rr-deck-pill');

    const coverUrl = playback.coverUrl || activeAlbum?.cover || '';
    if (coverUrl) {
      if (coverImg.getAttribute('src') !== coverUrl) coverImg.src = coverUrl;
      coverImg.hidden = false;
      discIcon.hidden = true;
    } else {
      coverImg.hidden = true;
      discIcon.hidden = false;
    }

    if (playback.trackId || activeAlbum) {
      titleEl.textContent = playback.title || activeAlbum?.title || '正在播放';
      const subParts = [playback.artist || activeArtist?.name, playback.album || activeAlbum?.title].filter(Boolean);
      subEl.textContent = subParts.join(' — ') || 'CD 机已装载';
    } else {
      titleEl.textContent = 'CD 机待命';
      subEl.textContent = '选择一张专辑放入 CD 机开始播放';
    }

    const dur = Math.max(0, Number(playback.duration) || 0);
    const pos = clamp(Number(playback.position) || 0, 0, dur || 1);
    const pct = dur > 0 ? (pos / dur) * 100 : 0;

    $('.rr-time-now').textContent = formatClock(pos);
    $('.rr-time-total').textContent = formatClock(dur);
    $('.rr-progress-fill').style.width = `${pct.toFixed(2)}%`;
    $('.rr-progress-rail').setAttribute('aria-valuenow', String(Math.round(pct)));

    const playBtn = act('togglePlay');
    const playUse = playBtn.querySelector('use');
    const label = playback.playing ? '暂停' : '播放';
    playBtn.setAttribute('aria-label', label);
    playBtn.title = `${label} (Space)`;
    playUse.setAttribute('href', playback.playing ? '#i-pause' : '#i-play');

    pillEl.textContent = state.loadingDisc
      ? 'LOADING'
      : state.awaitingPlayback
        ? 'PREPARING'
        : playback.playing
          ? 'PLAYING'
          : state.loadedAlbumId
            ? 'PAUSED'
            : 'STANDBY';
    root.classList.toggle('rr-playing', !!playback.playing);

    // 10 格 Rhine 点阵音量条
    const volLevel = Math.round(clamp(Number(playback.volume) || 0, 0, 100) / 10);
    const volDisabled = playback.volumeEnabled === false;
    volBarsEl.classList.toggle('is-disabled', volDisabled);
    volBarsEl.title = volDisabled ? '独占 / ASIO 模式请调节设备硬件音量' : `音量 ${Math.round(playback.volume || 0)}%`;
    if (!volBarsEl.childElementCount) {
      for (let i = 1; i <= 10; i++) {
        const b = document.createElement('button');
        b.type = 'button';
        b.className = 'rr-vol-bar';
        b.dataset.level = String(i);
        b.setAttribute('aria-label', `音量 ${i * 10}%`);
        b.onclick = () => options.onVolume?.(i * 10);
        volBarsEl.append(b);
      }
    }
    for (const bar of volBarsEl.children) {
      bar.classList.toggle('is-on', Number(bar.dataset.level) <= volLevel);
    }
  }

  function renderAll(animateNumber = false) {
    root.dataset.layer = String(state.layer);
    renderThemeButtons();
    renderCrumbs();
    renderAzRail();
    renderSortBar();
    renderFocusPanel(animateNumber);
    renderTrackPanel();
    renderTransportBar();
    pushSceneState();
  }

  // ---- 层级与动作控制 ----
  function snapshot() {
    return { layer: state.layer, artistIdx: state.artistIdx, selectedAlbumId: state.selectedAlbumId };
  }

  function transitionLayer(nextLayer, triggerLoad = false, recordHistory = true) {
    if (recordHistory && nextLayer !== state.layer) {
      past.push(snapshot());
      future.length = 0;
    }

    // 装载未提交前退出第三层 -> 取消装载 token，绝不发出 playTracks
    if (nextLayer < 3 && state.loadingDisc) {
      state.loadToken++;
      state.loadingDisc = false;
      state.awaitingPlayback = false;
    }

    state.layer = nextLayer;

    if (nextLayer === 3) {
      const artist = currentArtist();
      const album = currentAlbum();
      if (triggerLoad && album) {
        beginLoadAlbum(album, artist);
      } else if (state.loadedAlbumId) {
        const loaded = findAlbumById(state.loadedAlbumId);
        if (loaded) scene?.syncLoadedAlbum(loaded.album, loaded.artist.name);
      } else if (album) {
        beginLoadAlbum(album, artist);
      }
    }

    renderAll(true);
  }

  function beginLoadAlbum(album, artist) {
    if (!album) return;
    // 如果这张专辑已经装载并且正在播，直接聚焦看它，不重装不重播
    if (state.loadedAlbumId === album.albumId && isLoadedAlbumPlaying() && !state.loadingDisc) {
      scene?.syncLoadedAlbum(album, artist?.name || '');
      renderAll(false);
      return;
    }

    const token = ++state.loadToken;
    state.loadedAlbumId = album.albumId;
    state.loadedArtistId = artist?.artistId || album.artistId;
    state.loadingDisc = !!scene;
    state.awaitingPlayback = true;

    const commitPlay = committedToken => {
      if (committedToken !== state.loadToken) return; // 已被取消
      state.loadingDisc = false;
      renderTrackPanel();
      renderTransportBar();
      renderFocusPanel(false);
      options.onPlay?.(album);
    };

    if (scene) {
      scene.startLoadDisc(album, artist?.name || '', token, commitPlay);
    } else {
      commitPlay(token);
    }
    renderAll(true);
  }

  function playSingleTrack(trackId, album) {
    if (!trackId || state.loadingDisc) return;
    if (album) {
      state.loadedAlbumId = album.albumId;
      state.loadedArtistId = album.artistId;
    }
    state.awaitingPlayback = true;
    options.onPlayTrack?.(trackId, album);
    renderTrackPanel();
    renderTransportBar();
  }

  function selectArtist(idx, openDrawer = false) {
    const clamped = clamp(idx, 0, Math.max(0, artists.length - 1));
    const changed = clamped !== state.artistIdx;
    state.artistIdx = clamped;
    if (changed) {
      cachedSortedKey = '';
      const firstAlbum = getSortedAlbums(artists[clamped])[0];
      state.selectedAlbumId = firstAlbum?.albumId || null;
    }
    if (openDrawer) {
      transitionLayer(2, false, true);
    } else {
      renderAll(true);
    }
  }

  function selectAlbum(albumId) {
    if (!albumId || albumId === state.selectedAlbumId) return;
    state.selectedAlbumId = albumId;
    renderAll(true);
  }

  function stepFocus(delta) {
    if (state.layer === 1) {
      const next = clamp(state.artistIdx + delta, 0, Math.max(0, artists.length - 1));
      if (next !== state.artistIdx) selectArtist(next, false);
    } else if (state.layer === 2) {
      const list = getSortedAlbums();
      if (!list.length) return;
      const cur = Math.max(0, list.findIndex(a => a.albumId === state.selectedAlbumId));
      const next = clamp(cur + delta, 0, list.length - 1);
      if (list[next].albumId !== state.selectedAlbumId) selectAlbum(list[next].albumId);
    }
  }

  function back() {
    if (!searchModal.hidden) {
      closeSearch();
      return;
    }
    if (state.layer === 3) {
      transitionLayer(2, false, false);
      return;
    }
    if (state.layer === 2) {
      transitionLayer(1, false, false);
      return;
    }
    if (past.length) {
      future.push(snapshot());
      const prev = past.pop();
      state.artistIdx = clamp(prev.artistIdx, 0, Math.max(0, artists.length - 1));
      state.selectedAlbumId = prev.selectedAlbumId;
      transitionLayer(prev.layer, false, false);
      return;
    }
    options.onClose?.();
  }

  function forward() {
    if (!future.length) return;
    past.push(snapshot());
    const next = future.pop();
    state.artistIdx = clamp(next.artistIdx, 0, Math.max(0, artists.length - 1));
    state.selectedAlbumId = next.selectedAlbumId;
    transitionLayer(next.layer, false, false);
  }

  // ---- Rhine 极简检索弹窗 ----
  function renderSearchResults(query) {
    const q = String(query || '').trim().toLowerCase();
    const matches = [];
    for (let i = 0; i < artists.length; i++) {
      const a = artists[i];
      if (!q || a.name.toLowerCase().includes(q)) {
        matches.push({ artist: a, index: i });
      }
    }
    searchCount.textContent = q
      ? `匹配 ${matches.length} / ${artists.length} 位艺术家`
      : `共 ${artists.length} 位专辑艺术家`;

    const frag = document.createDocumentFragment();
    matches.slice(0, 80).forEach(({ artist, index }) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'rr-search-row';
      btn.setAttribute('role', 'option');
      btn.innerHTML = `
        <span class="rr-sr-idx">#${pad2(index + 1)}</span>
        <span class="rr-sr-name"></span>
        <span class="rr-sr-meta">${artist.albums.length} 张专辑</span>
      `;
      btn.querySelector('.rr-sr-name').textContent = artist.name;
      btn.onclick = () => {
        closeSearch();
        selectArtist(index, false);
        if (state.layer !== 1) transitionLayer(1, false, false);
      };
      frag.append(btn);
    });
    if (!matches.length) {
      const empty = document.createElement('p');
      empty.className = 'rr-search-empty';
      empty.textContent = '没有找到匹配的艺术家';
      frag.append(empty);
    }
    searchList.replaceChildren(frag);
  }

  function openSearch() {
    searchModal.hidden = false;
    searchInput.value = '';
    renderSearchResults('');
    requestAnimationFrame(() => searchInput.focus());
  }

  function closeSearch() {
    searchModal.hidden = true;
    root.focus();
  }

  // ---- 绑定事件 ----
  const abortCtrl = new AbortController();
  const on = (target, type, fn, opts = {}) => target.addEventListener(type, fn, { ...opts, signal: abortCtrl.signal });

  on(window, 'resize', syncTopInset);
  on(act('exit'), 'click', () => options.onClose?.());
  on(act('search'), 'click', openSearch);
  on(act('closeSearch'), 'click', closeSearch);
  on(searchModal, 'click', e => { if (e.target === searchModal) closeSearch(); });
  on(searchInput, 'input', e => renderSearchResults(e.target.value));
  on(searchInput, 'keydown', e => {
    if (e.key === 'Enter') {
      const first = searchList.querySelector('.rr-search-row');
      if (first) first.click();
    } else if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      closeSearch();
    }
  });

  root.querySelectorAll('[data-theme-choice]').forEach(btn => {
    on(btn, 'click', () => applyTheme(btn.dataset.themeChoice, true));
  });

  sortBar.querySelectorAll('[data-sort]').forEach(btn => {
    on(btn, 'click', () => {
      const key = btn.dataset.sort;
      if (state.sortKey === key) state.sortAsc = !state.sortAsc;
      else { state.sortKey = key; state.sortAsc = true; }
      cachedSortedKey = '';
      renderAll(false);
    });
  });

  on(act('primary'), 'click', () => {
    if (state.layer === 1) transitionLayer(2, false, true);
    else if (state.layer === 2) transitionLayer(3, true, true);
  });

  on(act('backToAlbums'), 'click', () => transitionLayer(2, false, false));

  on(act('gotoDeck'), 'click', () => {
    if (state.loadedAlbumId) {
      const found = findAlbumById(state.loadedAlbumId);
      if (found) {
        state.artistIdx = found.artistIdx;
        cachedSortedKey = '';
        state.selectedAlbumId = found.album.albumId;
      }
      transitionLayer(3, false, true);
    } else if (state.layer === 2) {
      transitionLayer(3, true, true);
    }
  });

  function sendControl(command) {
    if (state.loadingDisc) return;
    if (command === 'togglePlay') scene?.pressDeckKey();
    const loaded = findAlbumById(state.loadedAlbumId);
    const targetAlbum = loaded ? loaded.album : currentAlbum();
    if (command === 'togglePlay' && !state.loadedAlbumId && !playback.trackId && targetAlbum) {
      transitionLayer(3, true, true);
      return;
    }
    options.onControl?.(command, targetAlbum);
  }

  on(act('previous'), 'click', () => sendControl('previous'));
  on(act('next'), 'click', () => sendControl('next'));
  on(act('togglePlay'), 'click', () => sendControl('togglePlay'));

  // 进度细线点击/拖拽定位
  const progressRail = $('.rr-progress-rail');
  function seekAtClientX(clientX) {
    const dur = Number(playback.duration) || 0;
    if (dur <= 0) return;
    const rect = progressRail.getBoundingClientRect();
    if (!rect.width) return;
    const ratio = clamp((clientX - rect.left) / rect.width, 0, 1);
    const sec = ratio * dur;
    playback.position = sec;
    renderTransportBar();
    options.onSeek?.(sec);
  }
  on(progressRail, 'pointerdown', e => {
    if (e.button !== 0) return;
    seekAtClientX(e.clientX);
  });

  // 3D 舞台交互：悬停预览、单击拾取、滚轮平滑合并
  on(stageEl, 'pointermove', e => {
    if (!scene || state.layer !== 1) return;
    const hit = scene.pickAt(e.clientX, e.clientY);
    scene.setHoverArtist(hit?.type === 'artist' ? hit.index : -1);
    stageEl.style.cursor = hit ? 'pointer' : 'default';
  });

  on(stageEl, 'pointerleave', () => {
    scene?.setHoverArtist(-1);
    stageEl.style.cursor = 'default';
  });

  on(stageEl, 'click', e => {
    if (!scene) return;
    const hit = scene.pickAt(e.clientX, e.clientY);
    if (!hit) return;
    if (hit.type === 'artist') {
      // 第一层：单击抽屉直接锁定并抽出进入第二层
      selectArtist(hit.index, true);
    } else if (hit.type === 'album') {
      // 第二层：单击只选中预览，绝不自动切歌
      selectAlbum(hit.albumId);
    } else if (hit.type === 'deck') {
      // 第二层点击右侧立式 CD 机 -> 装载当前选中专辑
      transitionLayer(3, true, true);
    } else if (hit.type === 'deckCommand') {
      sendControl(hit.command);
    }
  });

  let wheelAccum = 0;
  let wheelCooldown = 0;
  on(stageEl, 'wheel', e => {
    if (state.layer >= 3) return;
    e.preventDefault();
    wheelAccum += e.deltaY;
    const now = performance.now();
    if (Math.abs(wheelAccum) < 18 && now < wheelCooldown) return;
    const dir = Math.sign(wheelAccum || e.deltaY);
    wheelAccum = 0;
    wheelCooldown = now + 85;
    stepFocus(dir);
  }, { passive: false });

  // 全局捕获键盘，彻底杜绝空格/方向键透传给背后播放条
  on(window, 'keydown', e => {
    if (e.defaultPrevented || e.ctrlKey || e.altKey || e.metaKey || e.isComposing) return;
    if (!searchModal.hidden) return;
    const targetTag = e.target?.tagName;
    if (targetTag === 'INPUT' || targetTag === 'TEXTAREA') return;

    const k = e.key;
    if (k === '/') {
      e.preventDefault();
      e.stopImmediatePropagation();
      openSearch();
      return;
    }
    if (k === 'Escape') {
      e.preventDefault();
      e.stopImmediatePropagation();
      back();
      return;
    }
    if (k === 'ArrowUp' || k === 'ArrowLeft') {
      if (state.layer < 3) {
        e.preventDefault();
        e.stopImmediatePropagation();
        stepFocus(-1);
      }
      return;
    }
    if (k === 'ArrowDown' || k === 'ArrowRight') {
      if (state.layer < 3) {
        e.preventDefault();
        e.stopImmediatePropagation();
        stepFocus(1);
      }
      return;
    }
    if (k === 'Enter' && !e.target?.closest?.('button')) {
      if (state.layer === 1) {
        e.preventDefault();
        e.stopImmediatePropagation();
        transitionLayer(2, false, true);
      } else if (state.layer === 2) {
        e.preventDefault();
        e.stopImmediatePropagation();
        transitionLayer(3, true, true);
      }
      return;
    }
    if (k === ' ' && !e.repeat) {
      e.preventDefault();
      e.stopImmediatePropagation();
      sendControl('togglePlay');
    }
  }, { capture: true });

  // 初始同步
  renderAll(false);

  return {
    back,
    forward,
    setHostTheme(mode) {
      if (followHostTheme) applyTheme(mode, false);
    },
    setPlaybackState(st) {
      if (!st || typeof st !== 'object') return;
      playback = {
        ...playback,
        playing: !!st.playing,
        trackId: st.trackId ?? playback.trackId,
        title: st.title ?? playback.title,
        artist: st.artist ?? playback.artist,
        album: st.album ?? playback.album,
        coverUrl: st.coverUrl ?? playback.coverUrl,
        position: Number.isFinite(st.position) ? st.position : playback.position,
        duration: Number.isFinite(st.duration) ? st.duration : playback.duration,
        volume: Number.isFinite(st.volume) ? st.volume : playback.volume,
        volumeEnabled: typeof st.volumeEnabled === 'boolean' ? st.volumeEnabled : playback.volumeEnabled,
      };

      // 识别当前真实播放曲目所属专辑（支持外部切歌、系统媒体键、刚打开时已在播）
      if (playback.trackId != null && !state.loadingDisc) {
        const match = findAlbumByTrackId(playback.trackId);
        if (match) {
          if (state.loadedAlbumId !== match.album.albumId) {
            state.loadedAlbumId = match.album.albumId;
            state.loadedArtistId = match.artist.artistId;
            scene?.syncLoadedAlbum(match.album, match.artist.name);
          }
          if (playback.playing) state.awaitingPlayback = false;
        }
      }

      scene?.setPlaying(isLoadedAlbumPlaying() || (playback.playing && !!state.loadedAlbumId));
      renderTransportBar();
      if (state.layer === 3) {
        renderTrackPanel();
        renderFocusPanel(false);
      } else if (state.layer === 2) {
        renderFocusPanel(false);
      }
    },
    updateData(nextData) {
      if (!nextData?.artists?.length) return;
      const keepArtistId = currentArtist()?.artistId;
      const keepAlbumId = state.selectedAlbumId;
      artists = nextData.artists;
      cachedSortedKey = '';
      lastAzKey = '';
      lastTicksKey = '';
      lastTrackListKey = '';

      const foundArtistIdx = artists.findIndex(a => a.artistId === keepArtistId);
      if (foundArtistIdx >= 0) {
        state.artistIdx = foundArtistIdx;
        const hasAlbum = artists[foundArtistIdx].albums.some(a => a.albumId === keepAlbumId);
        state.selectedAlbumId = hasAlbum ? keepAlbumId : artists[foundArtistIdx].albums[0]?.albumId || null;
      } else {
        state.artistIdx = 0;
        state.selectedAlbumId = artists[0]?.albums[0]?.albumId || null;
        if (state.layer > 1) state.layer = 1;
      }
      renderAll(false);
    },
    destroy() {
      clearTimeout(bumpTimer);
      state.loadToken++;
      abortCtrl.abort();
      scene?.destroy();
      root.remove();
      for (const el of inertElements) el.inert = false;
      opener?.focus?.();
    },
  };
}
