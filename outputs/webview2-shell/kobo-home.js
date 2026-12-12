// Celeste home. Album selection is independent of the playing session.
(() => {
  'use strict';
  const core = window.CelesteKoboCore;
  const layout = window.CelesteHomeLayout;
  const { $, I, esc, mmss, hm, api, toast, getAlbumMap, getTrackMap, getArtists,
    getCoverHtml, getQualityChipsHtml, observeTrackMetadata, getWaveformBars, setCrumbs } = core;
  const active = () => window.CelesteKobo.isActive() && ['home', 'overview'].includes(core.state.route);
  let snapshot = null, homeSelectedDay = '';
  let libraryEpoch = 0, queueEpoch = 0, queue = null;
  let selected = '', mode = 'recent', query = '', randomIds = [];
  let selectionBeforeSearch = '';
  let userPickedAlbum = false;
  let lastTrackId, lastPlaying, lastOrder, lastBusy;

  function localIsoDate(d) {
    const pad = n => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  }

  function heatLevel(count) {
    return count >= 20 ? 4 : count >= 10 ? 3 : count >= 5 ? 2 : count >= 1 ? 1 : 0;
  }

  function buildHeatmapHtml(snapshot) {
    const counts = snapshot?.dailyCounts || {};
    const start = new Date();
    start.setHours(0, 0, 0, 0);
    start.setDate(start.getDate() - ((start.getDay() + 6) % 7) - 77);
    const today = localIsoDate(new Date());
    let total = 0;
    let cells = '';
    for (let i = 0; i < 84; i++) {
      const d = new Date(start);
      d.setDate(start.getDate() + i);
      const key = localIsoDate(d);
      const future = key > today;
      const cnt = future ? 0 : Number(counts[key] || 0);
      total += cnt;
      const label = `${key}，${future ? '尚未到来' : cnt + ' 条播放记录'}`;
      cells += `<button type="button" class="k-heat-cell" data-heat-day="${key}" data-level="${heatLevel(cnt)}" aria-label="${esc(label)}" aria-pressed="${String(homeSelectedDay === key)}" title="${esc(label)}" ${future ? 'disabled' : ''}></button>`;
    }
    return {
      total,
      html: `
        <div class="k-heat-wrap">
          <div class="k-heat-days" aria-hidden="true"><span>一</span><span></span><span>三</span><span></span><span>五</span><span></span><span>日</span></div>
          <div class="k-heat-grid" role="grid" aria-label="近12周听歌足迹">${cells}</div>
        </div>
        <div class="k-heat-foot">
          <span>${total ? `近 12 周共 ${total.toLocaleString('zh-CN')} 条记录` : '播放歌曲后将自动记录足迹'}</span>
          <span class="k-heat-legend">少<i data-level="0"></i><i data-level="1"></i><i data-level="2"></i><i data-level="3"></i><i data-level="4"></i>多</span>
        </div>
        <div class="k-day-history" id="kobo-day-history" hidden></div>`
    };
  }

  async function loadHomeDayHistory(date, btn, cursor = 0) {
    homeSelectedDay = date;
    document.querySelectorAll('#kobo-page-view .k-heat-cell').forEach(c => {
      c.setAttribute('aria-pressed', String(c.dataset.heatDay === date));
    });
    const box = $('kobo-day-history');
    if (!box) return;
    box.hidden = false;
    if (!cursor) box.innerHTML = '<p class="k-status-note">正在读取当日记录…</p>';
    try {
      const data = api.isLive() ? await api.home.dayHistory(date, cursor, 100) : { total: 0, tracks: [] };
      if (homeSelectedDay !== date) return;
      if (!cursor) {
        box.innerHTML = `<div class="k-day-head"><strong>${esc(date)} · ${data.total || 0} 条记录</strong><button type="button" class="ib" id="kobo-day-close" style="width:24px;height:24px">${I('close')}</button></div>`;
        $('kobo-day-close')?.addEventListener('click', () => {
          homeSelectedDay = '';
          box.hidden = true;
          document.querySelectorAll('#kobo-page-view .k-heat-cell').forEach(c => c.setAttribute('aria-pressed', 'false'));
        });
      } else {
        box.querySelector('.k-day-more')?.remove();
      }
      const list = data.tracks || [];
      if (!cursor && !list.length) {
        const p = document.createElement('p');
        p.className = 'k-status-note';
        p.textContent = '这一天没有播放记录。';
        box.append(p);
      }
      list.forEach(item => {
        const row = document.createElement('button');
        row.type = 'button';
        row.className = 'k-day-row';
        row.disabled = !item.trackId;
        row.innerHTML = `<span class="ell"><strong>${esc(item.title || item.fileName || '未知曲目')}</strong><small class="ell">${esc(item.artist || '未知艺术家')}</small></span><time>${esc(item.time || '')}</time>`;
        if (item.trackId) row.addEventListener('click', () => api.playback.playTrack(item.trackId));
        box.append(row);
      });
      if (data.nextCursor !== null && data.nextCursor !== undefined) {
        const more = document.createElement('button');
        more.type = 'button';
        more.className = 'btn ghost k-day-more';
        more.textContent = '加载更多';
        more.addEventListener('click', () => loadHomeDayHistory(date, btn, data.nextCursor));
        box.append(more);
      }
    } catch (err) {
      box.innerHTML = `<p class="k-status-note">读取失败：${esc(err?.message || '未知错误')}</p>`;
    }
  }

  function shuffled(ids) {
    for (let i = ids.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [ids[i], ids[j]] = [ids[j], ids[i]];
    }
    return ids;
  }

  const action = (name, icon, title, label = '') =>
    `<button class="h-action" data-home-action="${name}" title="${title}" aria-label="${title}">${I(icon)}${label}</button>`;

  function renderHome(view) {
    setCrumbs([{label: '主页'}]);
    const tablet = layout.apply();
    query = $('kobo-search').value.trim().toLowerCase();
    view.innerHTML = `<div class="h-layout">
      ${tablet && (getTrackMap().size || api.getState().trackId) ? '' : `
      <section class="h-stage" aria-label="当前播放">
        <div id="h-sleeves">
          <div id="h-stack" aria-hidden="true"></div>
          <button id="h-art" aria-label="打开播放详情"></button>
        </div>
        <div id="h-current"></div>
        <aside id="h-queue" aria-label="播放队列"></aside>
      </section>`}
      <section class="h-browser" data-section="albums" aria-label="浏览曲库">
        <header class="h-heading">
          <div id="h-tabs"></div>
          <div class="h-actions">
            <button class="h-action" data-go="albums">全部专辑${I('right')}</button>
            ${action('prev','left','上一组专辑')}${action('next','right','下一组专辑')}
          </div>
        </header>
        <div id="h-shelf" data-scope-kind="albums"></div>
        <section id="h-album" hidden aria-label="专辑曲目"></section>
      </section>
      <section id="h-history" data-section="history" aria-label="听歌足迹"></section>
    </div>`;
    view.firstElementChild.onclick = onHomeClick;
    $('h-path').onclick = onHomeClick;
    $('h-nav').onclick = onHomeClick;
    $('kobo-scroll').onscroll = updateDock;
    updateDock();
    randomIds = randomIds.filter(id => getAlbumMap().has(id));
    if ($('h-current')) renderCurrent(api.getState());
    renderBrowser();
    if (tablet) layout.mount(view.firstElementChild);
    else {
      renderQueue();
      refreshQueue();
      refreshPath();
    }
    if (!tablet || layout.visible('history')) renderHistory();
    refreshSnapshot();
  }


  function updateDock() {
    if (!active()) return;
    const stage = document.querySelector('.h-stage');
    const docked = layout.tablet() || !!query || !stage || $('kobo-scroll').scrollTop > stage.offsetHeight * 0.72;
    $('kobo-root').classList.toggle('h-docked', docked);
  }

  function syncPaging() {
    const shelf = $('h-shelf');
    if (!shelf) return;
    const prev = document.querySelector('[data-home-action="prev"]');
    const next = document.querySelector('[data-home-action="next"]');
    prev.disabled = shelf.scrollLeft < 2;
    next.disabled = shelf.scrollLeft + shelf.clientWidth >= shelf.scrollWidth - 2;
  }
  window.addEventListener('resize', syncPaging);

  function discover() {
    randomIds = shuffled([...getAlbumMap().keys()]).slice(0, 24);
  }

  function renderBrowser(keepTracks = false) {
    const albums = getAlbumMap();
    const shelf = $('h-shelf');
    const recent = (snapshot?.recentAlbumIds || []).filter(id => albums.has(id));
    const matches = value => String(value || '').toLowerCase().includes(query);
    let list;
    if (query) {
      list = [...albums.values()].filter(al => matches(al.title) || matches(al.artist) ||
        al.tracks.some(t => matches(t.title) || matches(t.artist)));
      $('h-tabs').innerHTML = `<strong>搜索结果</strong><small>${list.length} 张专辑</small>${action('clear', 'close', '清空搜索')}`;
    } else {
      if (!randomIds.length) discover();
      const recentOn = (layout.tablet() || mode === 'recent') && recent.length > 0;
      list = (recentOn ? recent : randomIds).map(id => albums.get(id));
      $('h-tabs').innerHTML = layout.tablet() ? `<strong>${recentOn ? '最近聆听' : '探索专辑'}</strong>
        ${recentOn ? '' : action('discover','refresh','换一批专辑')}` :
        `${recent.length ? `<button data-home-action="recent" aria-pressed="${recentOn}">最近聆听</button>` : ''}
        <button data-home-action="discover" aria-pressed="${!recentOn}">探索曲库</button>
        ${!recentOn && list.length ? action('discover', 'refresh', '换一批专辑') : ''}`;
    }
    shelf.closest('.h-layout').classList.toggle('searching', !!query);
    if (query) $('kobo-scroll').scrollTop = 0;
    updateDock();
    $('h-album').hidden = !!list.length && !query && !userPickedAlbum;
    shelf.hidden = !list.length;
    if (!list.length) {
      shelf.onscroll = null;
      shelf.replaceChildren();
      const filtered = api.sourceFilter.get() !== 'all';
      $('h-album').innerHTML = `<div class="h-empty">${I(query ? 'search' : 'folder')}
        <h2>${query ? '没有找到匹配的音乐' : filtered ? '这个来源还没有音乐' : '将音乐文件夹加入曲库'}</h2>
        ${query ? action('clear', 'close', '清空搜索', '清空搜索') : filtered
          ? action('all', 'disc', '查看全部来源', '查看全部来源')
          : action('add', 'plus', '添加音乐文件夹', '选择文件夹')}</div>`;
      syncPaging();
      return;
    }
    const expanded = !$('h-album').hidden;
    const current = getTrackMap().get(api.getState().trackId || snapshot?.lastTrackId)?._koboAlbumId;
    // A temporary discovery selection must not win the race with playback history on startup.
    const preferPlaying = !userPickedAlbum && !query && mode === 'recent';
    const chosen = list.find(a => a.id === (preferPlaying ? current : selected)) || list[0];
    // Build large result sets incrementally. Arrow paging loads the next batch.
    const chosenIndex = list.indexOf(chosen);
    if (chosenIndex >= 24) list.unshift(...list.splice(chosenIndex, 1));
    shelf.replaceChildren();
    let start = 0;
    function appendBatch(size) {
      const batch = list.slice(start, start + size);
      shelf.insertAdjacentHTML('beforeend', batch.map(al => `
        <article data-album-id="${esc(al.id)}" data-album-track-ids="${esc(al.trackIds.join(','))}">
          <button class="h-cover" data-select="${esc(al.id)}" title="${esc(al.title)} · ${esc(al.artist)}">
            ${getCoverHtml(al.coverUrl, al.title)}
            <strong class="ell">${esc(al.title)}</strong><small class="ell">${esc(al.artist)}</small>
          </button>
          <button class="h-quick" data-play-album="${esc(al.id)}" title="播放整张专辑" aria-label="播放 ${esc(al.title)}">${I('play')}</button>
        </article>`).join(''));
      start += batch.length;
    }
    appendBatch(24);
    shelf.onscroll = () => {
      if (start < list.length && shelf.scrollWidth - shelf.scrollLeft < shelf.clientWidth * 2) appendBatch(24);
      syncPaging();
    };
    if (expanded) selectAlbum(chosen, keepTracks && chosen.id === selected && !!$('h-tracks'));
    else $('h-album').replaceChildren();
    syncPaging();
  }

  function selectAlbum(al, keepTracks = false) {
    $('h-album').hidden = false;
    selected = al.id;
    const shelf = $('h-shelf');
    for (const button of shelf.querySelectorAll('[data-select]')) {
      const on = button.dataset.select === selected;
      button.setAttribute('aria-pressed', on);
      if (on) {
        const left = button.getBoundingClientRect().left - shelf.getBoundingClientRect().left;
        if (left < 0 || left + button.offsetWidth > shelf.clientWidth) shelf.scrollLeft += left - 5;
      }
    }
    if (keepTracks) return;
    const meta = [al.year || '', `${al.tracks.length} 首`, hm(al.duration)].filter(Boolean);
    const box = $('h-album');
    box.innerHTML = `<header>
      <div class="h-info">
        <button class="h-title" data-go="album/${encodeURIComponent(al.id)}" title="查看专辑详情 · ${esc(al.title)}">
          <span class="ell">${esc(al.title)}</span>${I('right')}
        </button>
        <p class="ell" title="${esc(al.artist)} · ${esc(meta.join(' · '))}">
          <button data-go="albumArtist/${encodeURIComponent(al.artist)}">${esc(al.artist)}</button> · ${esc(meta.join(' · '))}
        </p>
      </div>
      <button class="h-play" data-play-album="${esc(al.id)}">${I('play')}播放全部</button>
      ${action('append', 'plus', '将整张专辑加入队列', '<span>加入队列</span>')}
      ${action('collapse','close','收起曲目')}
    </header>
    <div class="h-columns"><span>#</span><span>曲名</span><span>艺术家</span><span>音质</span><span>时长</span></div>
    <div id="h-tracks" data-scope-kind="tracks"></div>`;
    const rows = $('h-tracks');
    let shown = 0;
    const st = api.getState();
    const hit = query ? al.tracks.findIndex(t => t.title?.toLowerCase().includes(query)) : -1;
    const first = hit >= 0 ? hit : al.trackIds.indexOf(st.trackId);
    function append(size) {
      rows.querySelector('.h-more')?.remove();
      const batch = al.tracks.slice(shown, shown + size);
      rows.insertAdjacentHTML('beforeend', batch.map((t, i) => `
        <div class="h-track" data-track-id="${esc(t.id)}" tabindex="0">
          <button data-play="${esc(t.id)}" aria-label="播放 ${esc(t.title)}" title="播放">
            <span>${String(shown + i + 1).padStart(2, '0')}</span>${I('play')}
          </button>
          <strong class="ell" title="${esc(t.title)}">${esc(t.title)}</strong>
          <span class="ell" title="${esc(t.artist)}">${esc(t.artist)}</span>
          <span class="q ell">${getQualityChipsHtml(t)}</span>
          <time>${mmss(t.duration)}</time>
          <button class="h-action row-tools" data-append="${esc(t.id)}" title="加入队列" aria-label="加入队列 ${esc(t.title)}">${I('plus')}</button>
        </div>`).join(''));
      shown += batch.length;
      if (shown < al.tracks.length) rows.insertAdjacentHTML('beforeend', '<button class="h-more" data-more>加载更多曲目</button>');
      observeTrackMetadata(rows);
      syncRows(api.getState());
    }
    append(Math.max(100, first + 1));
    if (first >= 0) rows.scrollTop = rows.children[first].offsetTop;
    if (hit >= 0) rows.children[hit].classList.add('match');
    rows.onclick = e => { if (e.target.closest('[data-more]')) append(100); };
    rows.ondblclick = e => {
      const row = e.target.closest('.h-track');
      if (row && !e.target.closest('button')) api.playback.playTrack(row.dataset.trackId);
    };
    rows.onkeydown = e => {
      if (e.key === 'Enter' && e.target.matches('.h-track')) api.playback.playTrack(e.target.dataset.trackId);
    };
  }


  function syncRows(st) {
    for (const row of document.querySelectorAll('#h-tracks .h-track')) {
      const current = row.dataset.trackId === st.trackId;
      row.classList.toggle('current', current);
      const num = row.querySelector('button span');
      if (!num.dataset.number) num.dataset.number = num.textContent;
      if (current && st.playing) num.innerHTML = '<span class="eq"><b></b><b></b><b></b></span>';
      else num.textContent = num.dataset.number;
    }
  }

  function startingTrack() {
    const tracks = getTrackMap();
    return tracks.get(snapshot?.lastTrackId) || tracks.values().next().value;
  }

  function renderCurrent(st) {
    const track = st.trackId ? st : startingTrack();
    const album = getAlbumMap().get(getTrackMap().get(st.trackId || track?.id)?._koboAlbumId);
    const resume = !!track && track.id === snapshot?.lastTrackId;
    const filtered = !track && api.sourceFilter.get() !== 'all';
    const title = track?.title || (track ? '未命名曲目' : filtered ? '此来源暂无音乐' : '添加你的音乐');
    const artist = track?.artist || '';
    const cover = album?.coverUrl || track?.coverUrl;
    const status = st.busy ? '准备播放' : st.playing ? '正在播放' : st.trackId ? '已暂停' : resume ? '上次播放' : track ? '从曲库开始' : '音乐库';
    const primary = st.playing ? '暂停播放' : st.trackId ? '继续播放' : resume ? '播放上次歌曲' : track ? '开始播放' : filtered ? '查看全部来源' : '选择音乐文件夹';
    const art = $('h-art');
    art.closest('.h-layout').classList.toggle('no-library', !track);
    const url = cover || '';
    art.title = st.trackId ? '打开播放详情' : primary;
    art.setAttribute('aria-label', art.title);
    if (st.trackId) {
      art.dataset.go = 'now';
      delete art.dataset.homeAction;
    } else {
      delete art.dataset.go;
      art.dataset.homeAction = 'toggle';
    }
    if (art.dataset.cover !== url || (!url && art.dataset.seed !== title)) {
      art.dataset.cover = url;
      art.dataset.seed = title;
      art.innerHTML = getCoverHtml(cover, track?.album || title);
      const glow = $('h-ambient');
      glow.replaceChildren();
      if (url) {
        const img = new Image();
        img.alt = '';
        img.src = url;
        glow.append(img);
      }
    }
    lastTrackId = st.trackId;
    lastPlaying = st.playing;
    lastOrder = st.playbackOrder;
    lastBusy = st.busy;
    const titleLength = title.replace(/[^\x00-\xff]/g, 'xx').length;
    $('h-current').innerHTML = `
      <div class="h-status">${st.playing ? '<span class="eq"><b></b><b></b><b></b></span>' : I('disc')}
        ${status}<span class="ell" id="h-quality"></span>
      </div>
      <h1 class="${titleLength > 28 ? 'long' : titleLength > 16 ? 'medium' : ''}"><button ${st.trackId ? 'data-go="now"' : 'data-home-action="toggle"'} title="${esc(title)}">${esc(title)}</button></h1>
      <div class="h-meta">
        ${artist ? `<button class="ell" data-go="artist/${encodeURIComponent(artist)}">${esc(artist)}</button>` : ''}
        ${track?.album ? `<button class="ell" ${album ? `data-go="album/${encodeURIComponent(album.id)}"` : 'disabled'}>${esc(track.album)}</button>` : ''}
        ${!track ? (filtered ? '切换来源，浏览其他位置的音乐。' : '从本地文件夹导入，或在设置中连接网络曲库。') : ''}
      </div>
      ${st.trackId ? `<div id="h-wave" role="slider" tabindex="0" title="拖动调整播放进度" aria-label="播放进度"></div>
        <div class="h-times"><time id="h-pos"></time><time id="h-dur"></time></div>` : ''}
      <div class="h-controls">
        ${st.trackId ? action('previous','prev','上一首') : ''}
        ${action('toggle',st.playing ? 'pause' : track ? 'play' : filtered ? 'disc' : 'plus',primary,st.trackId ? '' : primary)}
        ${st.trackId ? action('skip','next','下一首') : ''}
        ${st.trackId ? `<span class="h-divider"></span>
          ${action('favorite','heart','喜欢当前歌曲')}
          ${action('order','order-' + (st.playbackOrder || 'ListLoop'),'切换播放顺序')}
          ${action('more','more','更多曲目操作')}` : ''}
      </div>`;
    const wave = $('h-wave');
    if (wave) {
      core.bindSeekBar(wave, ratio => {
        wave.dragging = true;
        const duration = api.getState().duration;
        syncWave({ position:ratio * duration, duration });
      }, ratio => {
        wave.dragging = false;
        if (api.getState().duration) api.playback.seek(ratio * api.getState().duration);
      });
      wave.onkeydown = e => {
        if (!['ArrowLeft','ArrowRight'].includes(e.key)) return;
        e.preventDefault();
        const {duration, position} = api.getState();
        api.playback.seek(Math.max(0, Math.min(duration, position + (e.key === 'ArrowLeft' ? -5 : 5))));
      };
      drawWave(st);
      if (!api.getWaveform(st.trackId) && api.isLive()) api.requestWaveform(st.trackId);
    }
    updateQuality(st);
  }

  function updateQuality(st) {
    const fav = $('h-current').querySelector('[data-home-action=favorite]');
    if (fav && fav.getAttribute('aria-pressed') !== String(!!st.favorite)) {
      fav.setAttribute('aria-pressed', String(!!st.favorite));
      fav.title = st.favorite ? '取消喜欢' : '喜欢当前歌曲';
      fav.setAttribute('aria-label', fav.title);
    }
    const quality = $('h-quality');
    const text = st.trackId ? st.quality || '' : '';
    if (quality.textContent !== text) quality.textContent = quality.title = text;
  }

  function drawWave(st) {
    const wave = $('h-wave');
    if (!wave) return;
    const peaks = api.getWaveform(st.trackId);
    wave.innerHTML = peaks?.length
      ? getWaveformBars(st.trackId, 120).map(h => `<i style="height:${h}%"></i>`).join('')
      : '';
    wave.head = 0;
    wave.removeAttribute('aria-valuenow');
    syncWave(st);
  }

  function syncWave(st) {
    const wave = $('h-wave');
    if (!wave) return;
    const ratio = st.duration ? Math.max(0, Math.min(1, st.position / st.duration)) : 0;
    const pct = (ratio * 100).toFixed(2);
    if (wave.getAttribute('aria-valuenow') !== pct) {
      wave.style.setProperty('--played', pct + '%');
      wave.setAttribute('aria-valuenow', pct);
      const head = Math.round(ratio * wave.childElementCount);
      const previous = wave.head || 0;
      for (let i = Math.min(head, previous); i < Math.max(head, previous); i++) {
        wave.children[i].classList.toggle('elapsed', i < head);
      }
      wave.head = head;

    }
    for (const [id, time] of [['h-pos',st.position],['h-dur',st.duration]]) {
      const text = mmss(time);
      if ($(id).textContent !== text) $(id).textContent = text;
    }
  }

  // A session snapshot describes the actual device path, including native DSD.
  // Never substitute the file's quality string for the negotiated output.
  let pathEpoch = 0, pathKey = '', lastRead = 0;
  function pathIdentity(st) {
    return [st.trackId, st.playing, st.busy, st.outputMode, st.outputDevice, st.quality].join('|');
  }

  function showPath(path, st) {
    const field = label => path?.fields?.find(f => f.label === label)?.value;
    const device = path?.dacDeviceName || field('输出设备') || st.outputDevice;
    const output = field('实际输出');
    const confirmed = path?.bitPerfect && path.bitPerfectConfirmed;
    const node = (icon, label, value, target, note) => `
      <button data-home-action="${target}" title="${esc(note || value || label)}">
        ${I(icon)}<span><small>${label}</small><strong class="ell">${esc(value || '—')}</strong></span>
      </button>`;
    $('h-path').innerHTML =
      node('music','音源',path?.sourceValue || (st.trackId ? st.quality : '等待播放'),'chain',path?.sourceNote) +
      node('wave','处理',path?.processValue || path?.stageTitle,'dsp',path?.stageNote) +
      node('hq','实际输出',output,'chain',path?.summaryLine) +
      node('vol',field('输出模式') || '输出设备',device || '音频设置','audio') +
      `<button data-home-action="chain" class="h-verdict ${confirmed ? 'confirmed' : ''}" title="${esc(path?.verdictReason || '查看音频链路')}">
        ${confirmed ? 'Bit-perfect' : '信号路径'}${I('right')}</button>`;
  }

  async function refreshPath() {
    const st = api.getState();
    const token = ++pathEpoch;
    const key = pathIdentity(st);
    if (key !== pathKey || !$('h-path').childElementCount) showPath(null, st);
    pathKey = key;
    lastRead = performance.now();
    if (!api.isLive() || !st.trackId || st.busy || document.hidden) return;
    try {
      const path = await api.audioChain.get();
      if (active() && !layout.tablet() && token === pathEpoch && key === pathIdentity(api.getState())) showPath(path, st);
    } catch {
      if (active() && token === pathEpoch) showPath(null, st);
    }
  }


  function renderQueue() {
    const box = $('h-queue');
    if (!queue) {
      box.innerHTML = '<p class="h-note">等待队列</p>';
      return;
    }
    const {tracks, total, currentIndex, revision} = queue;
    const upcoming = tracks.filter(t => t.index > currentIndex);
    const count = Math.max(0, total - currentIndex - 1);
    const next = queue.next;
    const wrap = next?.kind === 'track' && next.index === 0 && currentIndex === total - 1;
    const preview = wrap ? tracks.find(t => t.index === 0) : null;
    if (preview) upcoming.unshift(preview);
    const order = queue.order || api.getState().playbackOrder;
    const sequential = ['ListLoop', 'Sequential'].includes(order);
    const title = sequential ? '接下来' : '播放队列';
    $('h-stack').innerHTML = upcoming.slice(0, 2).reverse().map(t => getCoverHtml(t.coverUrl, t.album)).join('');
    const subtitle = wrap ? '循环回到首曲' : sequential ? '' : core.ORDER_NAMES[order];
    box.innerHTML = `<header class="h-queue-head">
        <strong>${title}</strong><small>${esc(subtitle)}</small>
        <button data-go="queue" title="完整队列">${total} 首 ${I('right')}</button>
      </header>
      <div class="h-list" data-scope-kind="queue">
        ${upcoming.map(t => `<div class="h-item" data-track-id="${esc(t.id)}" data-queue-index="${t.index}" data-queue-revision="${revision}">
          <button class="h-entry" data-jump title="播放 · ${esc(t.title)}">
            ${getCoverHtml(t.coverUrl || getTrackMap().get(t.id)?.coverUrl, t.album || t.title)}
            <span class="h-info"><strong class="ell">${esc(t.title)}</strong><small class="ell">${esc(t.artist)}</small></span>
            <time>${mmss(t.duration)}</time>
          </button>
          ${t.index > currentIndex + 1 ? `<button class="h-action row-tools" data-lift title="移到当前曲目之后" aria-label="移到当前曲目之后">${I('arrow-up')}</button>` : ''}
        </div>`).join('')}
        ${!upcoming.length ? `<div class="h-note">${I('queue')}<p>${total ? '已到队列末尾' : '队列为空'}</p>
          ${action('shuffle','shuffle','随心听','随心听')}</div>` : ''}
        ${count > upcoming.length ? '<button class="h-more" data-go="queue">查看完整队列</button>' : ''}
      </div>
      `;
  }

  async function refreshQueue() {
    if (!active() || !api.isLive() || layout.tablet()) return;
    const token = ++queueEpoch;
    try {
      let data = await api.queue.get(0);
      if (token !== queueEpoch || !active() || layout.tablet()) return;
      // The host serves pages of 200. Start at the actual occurrence, even for duplicate IDs.
      if (data.currentIndex >= 180 && data.currentIndex < data.total - 1 && data.total > data.tracks.length) {
        data = await api.queue.get(data.currentIndex);
      }
      if (token !== queueEpoch || !active() || layout.tablet()) return;
      if (queue?.revision === data.revision && queue.currentIndex === data.currentIndex &&
          queue.order === data.order && $('h-queue').querySelector('.h-list')) return;
      queue = data;
      renderQueue();
    } catch {
      if (active() && !layout.tablet() && token === queueEpoch) $('h-queue').innerHTML = action('retry', 'refresh', '重新读取队列', '重新读取队列');
    }
  }

  function renderHistory() {
    const history = $('h-history');
    const rank = (title, entries, artist) => !entries?.length ? '' : `<section><h3>${title}</h3>
      ${entries.map(item => `<button class="h-entry" data-go="${artist ? 'artist/' + encodeURIComponent(item.name) : 'album/' + encodeURIComponent(item.id)}">
        ${getCoverHtml(item.coverUrl, item.name || item.title)}
        <span class="ell">${esc(item.name || item.title)}</span><small>${item.count} 次</small>
      </button>`).join('')}</section>`;
    const summary = [['songs','歌曲',getTrackMap().size],['albums','专辑',getAlbumMap().size],
      ['artists','艺术家',getArtists().length],['favorites','喜欢',snapshot?.favoriteCount]];
    homeSelectedDay = '';
    history.innerHTML = `<nav aria-label="我的曲库">
      ${summary.map(([page, label, value]) => `<button data-go="${page}"><strong>${value?.toLocaleString('zh-CN') ?? '—'}</strong>${label}</button>`).join('')}
      ${action('add','plus','添加音乐文件夹','添加音乐')}
    </nav>
    <div class="h-journal">
      <section><h3>听歌足迹</h3>${snapshot && !snapshot.activityError ? buildHeatmapHtml(snapshot).html :
        action('retry-history', 'refresh', '重新读取足迹', '重新读取足迹')}</section>
      ${rank('常听艺术家', snapshot?.topArtists, true)}
      ${rank('常听专辑', snapshot?.topAlbums, false)}
    </div>`;
  }

  async function refreshSnapshot() {
    if (!active() || !api.isLive()) return;
    const token = ++libraryEpoch;
    try {
      const next = await api.home.get();
      if (!active() || libraryEpoch !== token) return;
      const changed = JSON.stringify(snapshot?.recentAlbumIds) !== JSON.stringify(next.recentAlbumIds);
      snapshot = next;
      if (changed && !query && (layout.tablet() || mode === 'recent')) renderBrowser(true);
      if ($('h-current') && !api.getState().trackId) renderCurrent(api.getState());
      if (!homeSelectedDay && (!layout.tablet() || layout.visible('history'))) renderHistory();
    } catch (err) {
      if (active() && libraryEpoch === token) toast(err.message || '读取听歌足迹失败');
    }
  }

  async function onHomeClick(e) {
    const btn = e.target.closest('button');
    if (!btn || !active()) return;
    const {homeAction, select, append, heatDay} = btn.dataset;
    if (select) {
      userPickedAlbum = true;
      selectAlbum(getAlbumMap().get(select));
      $('h-album').scrollIntoView({block:'nearest'});
      return;
    }
    if (homeAction === 'collapse') {
      if (query) { $('kobo-search').value = ''; query = ''; }
      userPickedAlbum = false;
      renderBrowser();
      return;
    }
    if (homeAction === 'home') {
      $('kobo-search').value = '';
      renderHome.search('');
      $('kobo-scroll').scrollTop = 0;
      return;
    }
    if (homeAction === 'favorite') return api.playback.favoriteCurrent();
    if (homeAction === 'previous') return api.playback.previous();
    if (homeAction === 'skip') return api.playback.next();
    if (homeAction === 'more') return window.CelesteTransport.open('more', btn);
    if (homeAction === 'chain') return api.overlays.openAudioChain();
    if (homeAction === 'audio') return api.overlays.openAudioSettings(btn);
    if (homeAction === 'dsp') return core.go('dsp');
    if (homeAction === 'order') return api.playback.cycleOrder();
    if (homeAction === 'toggle') {
      const st = api.getState();
      if (st.trackId || st.playing) return api.playback.togglePlay();
      const track = startingTrack();
      if (track) return api.playback.playTrack(track.id);
      if (api.sourceFilter.get() !== 'all') return api.sourceFilter.set('all');
      try { await api.folders.add(); } catch (err) { toast(err.message); }
      return;
    }
    if (heatDay) { loadHomeDayHistory(heatDay, btn); return; }
    if (homeAction === 'recent' || homeAction === 'discover') {
      mode = homeAction;
      userPickedAlbum = false;
      selected = '';
      if (mode === 'discover') discover();
      $('h-shelf').scrollLeft = 0;
      renderBrowser();
      return;
    }
    if (homeAction === 'prev' || homeAction === 'next') {
      const shelf = $('h-shelf');
      shelf.scrollBy({left: shelf.clientWidth * (homeAction === 'prev' ? -1 : 1), behavior: 'smooth'});
      return;
    }
    if (homeAction === 'room') return api.overlays.openRecordRoom();
    if (homeAction === 'shuffle') return api.playback.playAll(shuffled([...getTrackMap().keys()]).slice(0, 30));
    if (homeAction === 'clear') { $('kobo-search').value = ''; renderHome.search(''); return; }
    if (homeAction === 'all') return api.sourceFilter.set('all');
    if (homeAction === 'retry') return refreshQueue();
    if (homeAction === 'retry-history') return refreshSnapshot();
    try {
      if (homeAction === 'add') { await api.folders.add(); return; }
      if (homeAction === 'append' || append) {
        const trackIds = append ? [append] : getAlbumMap().get(selected).trackIds;
        btn.disabled = true;
        await api.trackAction.invoke('addQueue', {queue:false, trackIds});
        toast(`已将 ${trackIds.length} 首歌曲加入队列`);
      } else if (btn.matches('[data-jump],[data-lift]')) {
        const row = btn.closest('[data-queue-index]').dataset;
        const index = Number(row.queueIndex), rev = Number(row.queueRevision);
        if (btn.hasAttribute('data-jump')) await api.queue.play(rev, index, row.trackId);
        else await api.queue.move(index, queue.currentIndex + 1, rev, row.trackId);
      } else return;
    } catch (err) {
      toast(err.message || '操作失败');
    } finally {
      if (append || homeAction === 'append') btn.disabled = false;
    }
    refreshQueue();
  }

  renderHome.search = value => {
    if (!active()) return;
    const next = value.trim().toLowerCase();
    if (next && !query) selectionBeforeSearch = selected;
    if (query && !next) selected = selectionBeforeSearch;
    query = next;
    renderBrowser();
  };
  core.onStateSync((st, meta) => {
    if (!active()) return;
    if (layout.tablet()) {
      if (layout.sync(st)) syncRows(st);
      return;
    }
    if (!$('h-current')) return;
    if (lastTrackId !== st.trackId || lastPlaying !== st.playing || lastOrder !== st.playbackOrder || lastBusy !== st.busy) {
      queueMicrotask(refreshQueue);
      syncRows(st);
      renderCurrent(st);
    } else if (meta?.waveformUpdated) drawWave(st);
    else if (!$('h-wave')?.dragging) syncWave(st);
    updateQuality(st);
    if (!document.hidden && !core.state.nowOpen &&
        (pathIdentity(st) !== pathKey || (st.playing && performance.now() - lastRead > 12000))) {
      refreshPath();
    }
  });
  api.on('tracksChanged', refreshQueue);
  api.on('homeChanged', () => { refreshSnapshot(); refreshQueue(); });
  window.CelesteKoboHome = renderHome;
})();
