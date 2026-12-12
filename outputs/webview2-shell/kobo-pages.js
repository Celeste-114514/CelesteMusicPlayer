/* ==========================================================================
   KŌBŌ × Celeste — Full Real-Backend Page Renderers & Now Playing (Stage 3)
   Wires all 12 KŌBŌ category views + Album/Artist/Playlist details + Now Playing
   100% to window.CelesteApi (zero hardcoded demo catalogs in live WebView2).
   ========================================================================== */
(() => {
  'use strict';

  const core = window.CelesteKoboCore;
  if (!core) return;

  const {
    $, I, esc, coll, mmss, hm,
    ORDER_NAMES, OUTPUT_MODE_NAMES,
    api, state, toast,
    getTrackMap, getAlbumMap, getArtists, getAlbumArtists,
    getBrowseStats, getBrowsePlaylists, isBrowseLoaded,
    applyBrowseSnapshot, syncBrowseCache,
    getTrackChips, getQualityChipsHtml,
    getCoverHtml, getArtistAvatarHtml,
    formatOutputSpec, observeTrackMetadata,
    setCrumbs, go, closeNowSheet, renderCurrentRoute, bindSeekBar
  } = core;

  // ---- Shared UI Snippets ----
  const EQ_HTML = '<span class="eq"><i></i><i></i><i></i></span>';

  function numCell(trackId, num, st = api.getState()) {
    return st.trackId && st.trackId === trackId && st.playing
      ? EQ_HTML
      : `<span class="num">${num}</span>`;
  }

  function sortSelectHtml(kind, options, value) {
    return `<div class="sort-wrap"><span class="slbl">排序</span><select data-sort="${kind}" aria-label="排序">${
      options.map(([k, l]) => `<option value="${k}" ${k === value ? 'selected' : ''}>${esc(l)}</option>`).join('')
    }</select><svg class="i schev"><use href="#ki-down"/></svg></div>`;
  }

  function dirBtnHtml(kind, asc) {
    return `<button class="btn" data-dir="${kind}" title="切换升降序">${I(asc ? 'arrow-up' : 'arrow-down')}${asc ? '升序' : '降序'}</button>`;
  }

  function matchQuery(fields, query = state.query) {
    const q = String(query || '').trim().toLowerCase();
    if (!q) return true;
    return fields.some(v => String(v || '').toLowerCase().includes(q));
  }

  function trackStat(trackId) {
    return getBrowseStats().get(String(trackId || '')) || null;
  }

  function isTrackFav(track) {
    const st = trackStat(track?.id);
    if (st && typeof st.favorite === 'boolean') return st.favorite;
    return !!track?.favorite;
  }

  function trackRating(track) {
    const st = trackStat(track?.id);
    return Number(st?.rating ?? track?.rating ?? 0) || 0;
  }

  function trackPlayCount(track) {
    const st = trackStat(track?.id);
    return Number(st?.playCount ?? track?.playCount ?? 0) || 0;
  }

  function trackLastPlayed(track) {
    const st = trackStat(track?.id);
    return st?.lastPlayed || track?.lastPlayed || '';
  }

  function starsWidgetHtml(track) {
    const r = trackRating(track);
    let html = `<div class="stars" data-star-row="${esc(track.id)}">`;
    for (let v = 1; v <= 5; v++) {
      html += `<button type="button" class="${v <= r ? 'on' : ''}" data-star="${v}" data-tid="${esc(track.id)}" title="${v === r ? '清除评分' : v + ' 星'}">${I('star')}</button>`;
    }
    html += '</div>';
    return html;
  }

  function trackFormatMatch(track, fmt) {
    if (fmt === 'all') return true;
    const chipsText = getTrackChips(track).join(' ').toUpperCase();
    const pathText = String(track.sortPath || track.path || '').toUpperCase();
    const combined = chipsText + ' ' + pathText;
    if (fmt === 'hires') return /24BIT|32BIT|96KHZ|192KHZ|384KHZ|DSD|DSF|DFF/.test(combined);
    if (fmt === 'dsd') return /DSD|\.DSF|\.DFF|\bDSF\b|\bDFF\b/.test(combined);
    if (fmt === 'flac') return /FLAC/.test(combined);
    if (fmt === 'alac') return /ALAC|\.M4A/.test(combined);
    return true;
  }

  function albumCardHtml(al) {
    const st = api.getState();
    const isPlayingAlbum = !!st.trackId && al.trackIds.includes(st.trackId);
    const idsAttr = al.trackIds.join(',');
    return `<div class="rec ${isPlayingAlbum ? 'active' : ''}" data-album-id="${esc(al.id)}" data-album-track-ids="${esc(idsAttr)}" data-go="album/${encodeURIComponent(al.id)}">
      <div class="rec-art">${getCoverHtml(al.coverUrl, al.title, 'cv')}<button class="fab" type="button" data-play-album="${esc(al.id)}" title="播放这张专辑">${I(isPlayingAlbum && st.playing ? 'pause' : 'play')}</button></div>
      <div class="rec-top"><span>${al.year ? esc(al.year) : 'ALBUM'}</span><span>${al.trackIds.length} 首</span></div>
      <h3 class="ell" title="${esc(al.title)}">${esc(al.title)}</h3>
      <p class="ell" title="${esc(al.artist)}">${esc(al.artist)}</p>
    </div>`;
  }

  function playlistCoverHtml(pl) {
    if (pl.coverUrl) {
      return `<div class="mosaic has-cover"><img src="${esc(pl.coverUrl)}" loading="lazy" decoding="async" alt=""></div>`;
    }
    const tMap = getTrackMap();
    const urls = [];
    for (const id of (pl.trackIds || [])) {
      const u = tMap.get(String(id))?.coverUrl;
      if (u && !urls.includes(u)) urls.push(u);
      if (urls.length >= 4) break;
    }
    if (urls.length === 1) {
      return `<div class="mosaic has-cover"><img src="${esc(urls[0])}" loading="lazy" decoding="async" alt=""></div>`;
    }
    const cells = [0, 1, 2, 3].map(i => getCoverHtml(urls[i] || '', (pl.name || 'pl') + '-' + i, 'cv')).join('');
    return `<div class="mosaic">${cells}</div>`;
  }

  function huePair(seed) {
    const r = core.hash(seed || 'kobo');
    const h1 = Math.floor(r() * 360);
    const h2 = (h1 + 55 + Math.floor(r() * 140)) % 360;
    return [h1, h2];
  }

  function formatDateShort(iso) {
    if (!iso) return '—';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return String(iso);
    return d.toLocaleDateString('zh-CN');
  }

  // ---- Page-Level Live Caches ----
  let folderState = {
    roots: [],
    rootCount: 0,
    totalTracks: 0,
    expanded: new Set(),
    children: new Map(), // nodeId -> nodes[]
    current: null,
    tracks: [],
    loadingRoots: false,
    loadingSongs: false,
    loadedOnce: false,
    status: ''
  };
  let folderEpoch = 0;

  let queueState = {
    revision: -1,
    total: 0,
    currentIndex: -1,
    tracks: [],
    loading: false,
    status: '',
    drag: null,
    moving: false
  };
  let queueEpoch = 0;

  let overviewCache = new Map(); // "category:name" -> data
  let detailEpoch = 0;

  // =========================================================================
  // 2. SONGS PAGE (Pagination + Lazy trackInfo + Format Filter + Multi-Select)
  // =========================================================================
  let songSortCache;
  function getSortedSongs(all) {
    const index = getTrackMap();
    const { songSort, songAsc } = state;
    if (songSortCache?.index === index && songSortCache.key === songSort && songSortCache.ascending === songAsc) {
      return songSortCache.tracks;
    }
    const cmp = {
      title: (a, b) => coll.compare(a.title || '', b.title || ''),
      artist: (a, b) => coll.compare(a.artist || '', b.artist || ''),
      album: (a, b) => coll.compare(a.album || '', b.album || ''),
      year: (a, b) => (Number(a.year) || 0) - (Number(b.year) || 0),
      duration: (a, b) => (Number(a.duration) || 0) - (Number(b.duration) || 0),
      genre: (a, b) => coll.compare(a.genre || '', b.genre || ''),
      track: (a, b) => (Number(a.track) || 0) - (Number(b.track) || 0),
      sortPath: (a, b) => coll.compare(a.sortPath || a.id || '', b.sortPath || b.id || '')
    }[songSort] || ((a, b) => coll.compare(a.title || '', b.title || ''));
    const tracks = all.slice().sort((a, b) => (cmp(a, b) || coll.compare(a.title || '', b.title || '')) * (songAsc ? 1 : -1));
    songSortCache = { index, key: songSort, ascending: songAsc, tracks };
    return tracks;
  }

  function renderSongs(view) {
    setCrumbs([{ label: '主页', route: 'home' }, { label: '歌曲' }]);
    const all = api.getLibrary();
    const sorted = getSortedSongs(all);
    const query = String(state.query || '').trim().toLowerCase();
    const list = query || state.songFmt !== 'all'
      ? sorted.filter(t => (!query || matchQuery([t.title, t.artist, t.album, t.genre], query)) && trackFormatMatch(t, state.songFmt))
      : sorted;
    const totalDur = list.reduce((s, t) => s + (Number(t.duration) || 0), 0);
    const visible = list.slice(0, state.songLimit);
    const fmts = [['all', 'ALL'], ['hires', 'HI-RES 24BIT'], ['dsd', 'DSD'], ['flac', 'FLAC'], ['alac', 'ALAC']];
    function songRows(tracks, offset = 0) {
      const st = api.getState();
      return tracks.map((t, i) => `
        <div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" tabindex="0">
          <span class="n" data-play="${esc(t.id)}">${numCell(t.id, offset + i + 1, st)}</span>
          ${getCoverHtml(t.coverUrl, t.album || t.title)}
          <div class="tt ell" title="${esc(t.title)}">${esc(t.title)}</div>
          <div class="ts link ell" data-go="artist/${encodeURIComponent(t.artist || '未知艺术家')}">${esc(t.artist || '未知艺术家')}</div>
          <div class="ts link ell" ${t._koboAlbumId ? `data-go="album/${encodeURIComponent(t._koboAlbumId)}"` : ''}>${esc(t.album || '未知专辑')}</div>
          <div class="q">${getQualityChipsHtml(t)}</div>
          <button type="button" class="fav-btn ${isTrackFav(t) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
          <div class="dur r">${mmss(t.duration)}</div>
        </div>`).join('');
    }

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">YOUR MUSIC LIBRARY</p>
          <h1>歌曲</h1>
          <p class="meta"><span class="mono">${list.length.toLocaleString('zh-CN')}</span> 首歌曲<span class="dot"></span>${hm(totalDur)}</p>
        </div>
        <div class="actions">
          <button type="button" class="btn primary" id="kobo-songs-play-all" ${list.length ? '' : 'disabled'}>${I('play')}播放所有歌曲</button>
          ${sortSelectHtml('song', [
            ['title', '标题'], ['artist', '艺术家'], ['album', '专辑'], ['year', '年份'],
            ['duration', '时长'], ['genre', '流派'], ['track', '音轨号'], ['sortPath', '文件路径']
          ], state.songSort)}
          ${dirBtnHtml('song', state.songAsc)}
        </div>
      </div>
      <div class="filter-strip">${fmts.map(([k, l]) => `<button type="button" class="fchip ${state.songFmt === k ? 'on' : ''}" data-fmt="${k}">${l}</button>`).join('')}</div>
      ${visible.length ? `
        <div class="table-card" id="kobo-songs-table" data-scope-kind="tracks">
          <div class="thead"><span style="text-align:center">#</span><span></span><span>歌曲 / 标题</span><span>艺术家</span><span>专辑</span><span>采样规格</span><span></span><span class="r">时长</span></div>
          ${songRows(visible)}
        </div>
        ${list.length > state.songLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-songs-more">加载更多（已显示 ${visible.length} / ${list.length}）</button></div>` : ''}
      ` : `<div class="k-empty">${all.length ? '没有找到匹配的歌曲，试试切换筛选条件或清除搜索。' : '曲库中还没有歌曲，前往「文件夹」或「设置 → 网络」添加音乐。'}</div>`}
    </section>`;

    $('kobo-songs-play-all')?.addEventListener('click', () => api.playback.playAll(list.map(t => t.id)));
    $('kobo-songs-more')?.addEventListener('click', event => {
      const table = $('kobo-songs-table');
      const previous = state.songLimit;
      const firstNewChild = table.childElementCount;
      state.songLimit += 120;
      table.insertAdjacentHTML('beforeend', songRows(list.slice(previous, state.songLimit), previous));
      observeTrackMetadata(table, firstNewChild);
      const button = event.currentTarget;
      if (state.songLimit >= list.length) button.parentElement.remove();
      else button.textContent = `加载更多（已显示 ${state.songLimit} / ${list.length}）`;
    });
    view.querySelectorAll('[data-fmt]').forEach(b => b.addEventListener('click', () => {
      state.songFmt = b.dataset.fmt;
      state.songLimit = 80;
      renderSongs(view);
      observeTrackMetadata(view);
    }));
  }

  // =========================================================================
  // 3. ALBUMS & ALBUM DETAIL (Real collectionOverview + Multi-Disc + Multi-Select)
  // =========================================================================
  function sortAlbums(list, key, asc) {
    const out = [...list];
    if (key === 'random') {
      for (let i = out.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [out[i], out[j]] = [out[j], out[i]];
      }
      return out;
    }
    const cmp = {
      title: (a, b) => coll.compare(a.title, b.title),
      artist: (a, b) => coll.compare(a.artist, b.artist),
      year: (a, b) => (a.year || 0) - (b.year || 0),
      added: (a, b) => (Number(a.addedOrder) || 0) - (Number(b.addedOrder) || 0),
      trackCount: (a, b) => a.trackIds.length - b.trackIds.length,
      duration: (a, b) => a.duration - b.duration
    }[key] || ((a, b) => coll.compare(a.title, b.title));
    out.sort((a, b) => (cmp(a, b) || coll.compare(a.title, b.title)) * (asc ? 1 : -1));
    return out;
  }

  function renderAlbums(view) {
    setCrumbs([{ label: '主页', route: 'home' }, { label: '专辑' }]);
    const all = [...getAlbumMap().values()];
    const filtered = all.filter(a => matchQuery([a.title, a.artist, a.year]));
    const list = sortAlbums(filtered, state.albumSort, state.albumAsc);
    const visible = list.slice(0, state.albumLimit);

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">EVERY RECORD, A LITTLE WORLD</p>
          <h1>专辑</h1>
          <p class="meta"><span class="mono">${list.length.toLocaleString('zh-CN')}</span> 张专辑<span class="dot"></span><span class="mono">${api.getLibrary().length.toLocaleString('zh-CN')}</span> 首歌曲</p>
        </div>
        <div class="actions">
          <button type="button" class="btn" id="kobo-albums-multi">多选</button>
          ${sortSelectHtml('album', [
            ['title', '专辑名称'], ['artist', '艺术家'], ['year', '发行年份'],
            ['added', '添加顺序'], ['random', '随机'], ['trackCount', '曲目数'], ['duration', '总时长']
          ], state.albumSort)}
          ${dirBtnHtml('album', state.albumAsc)}
        </div>
      </div>
      ${visible.length ? `
        <div class="agrid" id="kobo-albums-grid" data-scope-kind="albums">${visible.map(albumCardHtml).join('')}</div>
        ${list.length > state.albumLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-albums-more">加载更多（已显示 ${visible.length} / ${list.length}）</button></div>` : ''}
      ` : '<div class="k-empty">没有找到相关专辑。</div>'}
    </section>`;

    $('kobo-albums-multi')?.addEventListener('click', () => window.CelesteTrackMenu?.enterMultiSelect?.($('kobo-albums-grid')));
    $('kobo-albums-more')?.addEventListener('click', event => {
      const previous = state.albumLimit;
      state.albumLimit += 80;
      $('kobo-albums-grid').insertAdjacentHTML('beforeend', list.slice(previous, state.albumLimit).map(albumCardHtml).join(''));
      const button = event.currentTarget;
      if (state.albumLimit >= list.length) button.parentElement.remove();
      else button.textContent = `加载更多（已显示 ${state.albumLimit} / ${list.length}）`;
    });
  }

  function renderOverviewStats(targetEl, data, fallbackItems) {
    if (!targetEl) return;
    const rows = data
      ? [
          ['歌曲', data.trackCount != null ? `${data.trackCount} 首` : fallbackItems[0][1]],
          ['专辑 / 碟片', data.albumCount != null ? `${data.albumCount} 张` : (data.discCount != null ? `${data.discCount} 碟` : fallbackItems[1][1])],
          ['总时长', data.totalDurationText || fallbackItems[2][1]],
          ['年份', data.yearRange || fallbackItems[3][1]],
          ['来源', data.sourceSummary || fallbackItems[4][1]],
          ['格式 / 流派', data.formatSummary || data.genreSummary || fallbackItems[5][1]]
        ]
      : fallbackItems;
    targetEl.innerHTML = rows.map(([k, v]) => `<div><small>${esc(k)}</small><strong class="ell" title="${esc(v)}">${esc(v)}</strong></div>`).join('');
  }

  function renderAlbumDetail(view, parts) {
    const id = parts[0] || '';
    const al = getAlbumMap().get(id) || [...getAlbumMap().values()][0];
    if (!al) {
      setCrumbs([{ label: '主页', route: 'home' }, { label: '专辑', route: 'albums' }]);
      view.innerHTML = '<section class="k-page"><div class="k-empty">未找到该专辑。</div></section>';
      return;
    }
    setCrumbs([{ label: '主页', route: 'home' }, { label: '专辑', route: 'albums' }, { label: al.title }]);

    const st = api.getState();
    const tracks = [...al.tracks].sort((a, b) => (Number(a.disc) || 1) - (Number(b.disc) || 1) || (Number(a.track) || 0) - (Number(b.track) || 0));
    const discs = new Map();
    tracks.forEach(t => {
      const d = Number(t.disc) || 1;
      if (!discs.has(d)) discs.set(d, []);
      discs.get(d).push(t);
    });
    const [h1] = huePair(al.title);
    const genres = [...new Set(tracks.map(t => t.genre).filter(Boolean))].join(' / ') || '—';
    const localCount = tracks.filter(t => !t.remote).length;
    const remoteCount = tracks.length - localCount;
    const sourceText = remoteCount && localCount ? `本地 ${localCount} · 网络 ${remoteCount}` : remoteCount ? `网络 ${remoteCount} 首` : `本地 ${localCount} 首`;

    const fallbackStats = [
      ['歌曲', `${tracks.length} 首`],
      ['碟片', `${discs.size} 碟`],
      ['总时长', hm(al.duration)],
      ['发行年份', al.year ? String(al.year) : '—'],
      ['来源', sourceText],
      ['流派', genres]
    ];

    let tracksHtml = '';
    for (const [discNo, list] of discs.entries()) {
      tracksHtml += `<div class="disc-row">${I('disc')}DISC ${discNo} · ${list.length} TRACKS</div>`;
      tracksHtml += list.map((t, idx) => `
        <div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" tabindex="0">
          <span class="n" data-play="${esc(t.id)}">${numCell(t.id, Number(t.track) || idx + 1)}</span>
          <div class="tt ell" title="${esc(t.title)}">${esc(t.title)}</div>
          <div class="q">${getQualityChipsHtml(t)}</div>
          <button type="button" class="fav-btn ${isTrackFav(t) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
          <div class="dur r">${mmss(t.duration)}</div>
        </div>`).join('');
    }

    view.innerHTML = `<section class="k-page">
      <div class="hero" style="--h1:${h1}">
        <div class="hero-vinyl"><div class="disc-out"></div>${getCoverHtml(al.coverUrl, al.title)}</div>
        <div>
          <p class="k-eyebrow">FROM FIRST TRACK TO LAST</p>
          <h1>${esc(al.title)}</h1>
          <span class="by" data-go="artist/${encodeURIComponent(al.artist)}">${esc(al.artist)}</span>
          <div class="facts">
            ${al.year ? `<span>${I('cal')}${al.year} 年</span>` : ''}
            <span>${I('music')}${tracks.length} 首歌曲</span>
            <span>${I('clock')}${hm(al.duration)}</span>
            <span>${I('tag')}${esc(genres)}</span>
          </div>
          <div class="actions" style="justify-content:flex-start">
            <button type="button" class="btn primary" id="kobo-album-play">${I('play')}播放这张专辑</button>
            <button type="button" class="btn" id="kobo-album-queue">${I('queue')}添加至播放队列</button>
            <button type="button" class="btn icon" id="kobo-album-more" data-album-id="${esc(al.id)}" data-album-track-ids="${esc(al.trackIds.join(','))}" title="专辑更多操作">${I('more')}</button>
          </div>
        </div>
        <div class="stats" id="kobo-detail-stats"></div>
      </div>
      <div class="table-card arows" data-scope-kind="tracks">
        <div class="thead"><span style="text-align:center">#</span><span>曲目标题</span><span>采样规格</span><span></span><span class="r">时长</span></div>
        ${tracksHtml}
      </div>
    </section>`;

    const statsEl = $('kobo-detail-stats');
    const cacheKey = `albums:${al.title}`;
    renderOverviewStats(statsEl, overviewCache.get(cacheKey), fallbackStats);
    if (api.isLive() && !overviewCache.has(cacheKey)) {
      const token = ++detailEpoch;
      api.collection.overview('albums', al.title).then(data => {
        if (!data) return;
        overviewCache.set(cacheKey, data);
        if (token === detailEpoch) renderOverviewStats($('kobo-detail-stats'), data, fallbackStats);
      }).catch(() => {});
    }

    $('kobo-album-play')?.addEventListener('click', () => api.playback.playAll(al.trackIds));
    $('kobo-album-queue')?.addEventListener('click', async () => {
      try {
        await api.trackAction.invoke('addQueue', { queue: false, trackIds: al.trackIds });
        toast(`已将《${al.title}》添加至播放队列`);
      } catch (err) { toast(err?.message || '添加失败'); }
    });
    $('kobo-album-more')?.addEventListener('click', e => {
      const r = e.currentTarget.getBoundingClientRect();
      window.CelesteTrackMenu?.open?.(e.currentTarget, r.left, r.bottom + 6);
    });
  }

  // =========================================================================
  // 4. ARTISTS / ALBUM ARTISTS & DETAIL
  // =========================================================================
  function renderArtists(view, isAA) {
    setCrumbs([{ label: '主页', route: 'home' }, { label: isAA ? '专辑艺人' : '艺术家' }]);
    const source = isAA ? getAlbumArtists() : getArtists();
    const list = source.filter(ar => matchQuery([ar.name]));
    const cmp = {
      name: (a, b) => coll.compare(a.name, b.name),
      songCount: (a, b) => a.tracks.length - b.tracks.length,
      albumCount: (a, b) => a.albums.length - b.albums.length,
      duration: (a, b) => a.duration - b.duration,
      year: (a, b) => a.latestYear - b.latestYear
    }[state.artistSort] || ((a, b) => coll.compare(a.name, b.name));
    list.sort((a, b) => (cmp(a, b) || coll.compare(a.name, b.name)) * (state.artistAsc ? 1 : -1));
    const visible = list.slice(0, state.artistLimit);
    const prefix = isAA ? 'albumArtist' : 'artist';

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">${isAA ? 'FROM THE CREATORS' : 'THE VOICES IN YOUR COLLECTION'}</p>
          <h1>${isAA ? '专辑艺人' : '艺术家'}</h1>
          <p class="meta">共 <span class="mono">${list.length.toLocaleString('zh-CN')}</span> 位<span class="dot"></span><span class="mono">${api.getLibrary().length.toLocaleString('zh-CN')}</span> 首歌曲</p>
        </div>
        <div class="actions">
          <div class="seg">
            <button type="button" class="${!isAA ? 'on' : ''}" data-go="artists">艺术家</button>
            <button type="button" class="${isAA ? 'on' : ''}" data-go="albumArtists">专辑艺人</button>
          </div>
          ${sortSelectHtml('artist', [
            ['name', '名称'], ['songCount', '歌曲数'], ['albumCount', '专辑数'],
            ['duration', '总时长'], ['year', '最新发行年份']
          ], state.artistSort)}
          ${dirBtnHtml('artist', state.artistAsc)}
        </div>
      </div>
      ${visible.length ? `
        <div class="argrid">${visible.map(ar => `
          <div class="arcard" data-go="${prefix}/${encodeURIComponent(ar.name)}" data-artist-name="${esc(ar.name)}" data-artist-aa="${isAA ? '1' : '0'}">
            ${getArtistAvatarHtml(ar)}
            <h3 class="ell" title="${esc(ar.name)}">${esc(ar.name)}</h3>
            <p>${ar.tracks.length} 首歌曲 · ${ar.albums.length} 张专辑</p>
          </div>`).join('')}
        </div>
        ${list.length > state.artistLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-artists-more">加载更多（已显示 ${visible.length} / ${list.length}）</button></div>` : ''}
      ` : '<div class="k-empty">没有找到相关艺术家。</div>'}
    </section>`;

    $('kobo-artists-more')?.addEventListener('click', () => { state.artistLimit += 80; renderArtists(view, isAA); });
  }

  function renderArtistDetail(view, parts, isAA) {
    const name = parts[0] || '';
    const tab = parts[1] === 'albums' ? 'albums' : 'songs';
    const pool = isAA ? getAlbumArtists() : getArtists();
    const ar = pool.find(x => x.name === name) || pool[0];
    const listRoute = isAA ? 'albumArtists' : 'artists';
    const prefix = isAA ? 'albumArtist' : 'artist';

    if (!ar) {
      setCrumbs([{ label: '主页', route: 'home' }, { label: isAA ? '专辑艺人' : '艺术家', route: listRoute }]);
      view.innerHTML = '<section class="k-page"><div class="k-empty">未找到该艺术家。</div></section>';
      return;
    }

    setCrumbs([
      { label: '主页', route: 'home' },
      { label: isAA ? '专辑艺人' : '艺术家', route: listRoute },
      { label: ar.name }
    ]);

    const enc = encodeURIComponent(ar.name);
    const st = api.getState();
    const years = ar.tracks.map(t => Number(t.year) || 0).filter(y => y > 0);
    const yr = years.length ? (Math.min(...years) === Math.max(...years) ? String(years[0]) : `${Math.min(...years)}–${Math.max(...years)}`) : '—';
    const genres = [...new Set(ar.tracks.map(t => t.genre).filter(Boolean))].join(' / ') || '—';
    const localCount = ar.tracks.filter(t => !t.remote).length;
    const remoteCount = ar.tracks.length - localCount;
    const sourceText = remoteCount && localCount ? `本地 ${localCount} · 网络 ${remoteCount}` : remoteCount ? `网络 ${remoteCount} 首` : `本地 ${localCount} 首`;

    const fallbackStats = [
      ['歌曲', `${ar.tracks.length} 首`],
      ['专辑', `${ar.albums.length} 张`],
      ['时长', hm(ar.duration)],
      ['年份', yr],
      ['来源', sourceText],
      ['流派', genres]
    ];

    const sortedSongs = [...ar.tracks].sort((a, b) => {
      const cmp = {
        title: (x, y) => coll.compare(x.title || '', y.title || ''),
        album: (x, y) => coll.compare(x.album || '', y.album || ''),
        year: (x, y) => (Number(x.year) || 0) - (Number(y.year) || 0),
        duration: (x, y) => (Number(x.duration) || 0) - (Number(y.duration) || 0),
        track: (x, y) => (Number(x.track) || 0) - (Number(y.track) || 0)
      }[state.artistDetailSongSort] || ((x, y) => coll.compare(x.title || '', y.title || ''));
      return cmp(a, b) * (state.artistDetailSongAsc ? 1 : -1);
    });

    const sortedAlbums = sortAlbums(ar.albums, state.artistDetailAlbumSort, state.artistDetailAlbumAsc);

    const contentHtml = tab === 'albums'
      ? `<div class="agrid" id="kobo-artist-albums-grid" data-scope-kind="albums">${sortedAlbums.map(albumCardHtml).join('')}</div>`
      : `<div class="table-card drows" data-scope-kind="tracks">
          <div class="thead"><span style="text-align:center">#</span><span></span><span>歌曲标题</span><span>所属专辑</span><span>采样规格</span><span></span><span class="r">时长</span></div>
          ${sortedSongs.slice(0, state.songLimit).map((t, i) => `
            <div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" tabindex="0">
              <span class="n" data-play="${esc(t.id)}">${numCell(t.id, i + 1)}</span>
              ${getCoverHtml(t.coverUrl, t.album || t.title)}
              <div class="tt ell">${esc(t.title)}</div>
              <div class="ts link ell" ${t._koboAlbumId ? `data-go="album/${encodeURIComponent(t._koboAlbumId)}"` : ''}>${esc(t.album || '未知专辑')}${t.year ? ` (${t.year})` : ''}</div>
              <div class="q">${getQualityChipsHtml(t)}</div>
              <button type="button" class="fav-btn ${isTrackFav(t) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
              <div class="dur r">${mmss(t.duration)}</div>
            </div>`).join('')}
        </div>
        ${sortedSongs.length > state.songLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-artist-songs-more">加载更多（已显示 ${state.songLimit} / ${sortedSongs.length}）</button></div>` : ''}`;

    view.innerHTML = `<section class="k-page">
      <div class="hero artist">
        ${getArtistAvatarHtml(ar)}
        <div>
          <p class="k-eyebrow">${isAA ? 'ALBUM ARTIST · 专辑艺人详情' : 'ARTIST · 艺术家详情'}</p>
          <h1>${esc(ar.name)}</h1>
          <p class="meta">收藏的声音，汇成一个音乐世界。年份按库内歌曲的发行年份统计。</p>
          <div class="actions" style="justify-content:flex-start;margin-top:14px">
            <button type="button" class="btn primary" id="kobo-ar-play">${I('play')}播放全部歌曲</button>
            <button type="button" class="btn" id="kobo-ar-queue">${I('queue')}添加至播放队列</button>
          </div>
        </div>
        <div class="stats" id="kobo-detail-stats"></div>
      </div>

      <div class="block-bar" style="margin-bottom:14px">
        <div class="seg" role="group" aria-label="艺术家内容切换">
          <button type="button" class="${tab === 'songs' ? 'on' : ''}" data-go="${prefix}/${enc}">歌曲 (${ar.tracks.length})</button>
          <button type="button" class="${tab === 'albums' ? 'on' : ''}" data-go="${prefix}/${enc}/albums">专辑 (${ar.albums.length})</button>
        </div>
        <div class="actions">
          ${tab === 'albums' ? '<button type="button" class="btn" id="kobo-ar-albums-multi">多选</button>' : ''}
          ${tab === 'albums'
            ? sortSelectHtml('artistDetailAlbum', [['title', '专辑名称'], ['year', '发行年份'], ['trackCount', '曲目数'], ['duration', '总时长']], state.artistDetailAlbumSort) + dirBtnHtml('artistDetailAlbum', state.artistDetailAlbumAsc)
            : sortSelectHtml('artistDetailSong', [['title', '名称'], ['album', '专辑'], ['year', '年份'], ['duration', '时长'], ['track', '音轨号']], state.artistDetailSongSort) + dirBtnHtml('artistDetailSong', state.artistDetailSongAsc)}
        </div>
      </div>

      ${contentHtml}
    </section>`;

    const cat = isAA ? 'albumArtists' : 'artists';
    const cacheKey = `${cat}:${ar.name}`;
    renderOverviewStats($('kobo-detail-stats'), overviewCache.get(cacheKey), fallbackStats);
    if (api.isLive() && !overviewCache.has(cacheKey)) {
      const token = ++detailEpoch;
      api.collection.overview(cat, ar.name).then(data => {
        if (!data) return;
        overviewCache.set(cacheKey, data);
        if (token === detailEpoch) renderOverviewStats($('kobo-detail-stats'), data, fallbackStats);
      }).catch(() => {});
    }

    $('kobo-ar-play')?.addEventListener('click', () => api.playback.playAll(sortedSongs.map(t => t.id)));
    $('kobo-ar-queue')?.addEventListener('click', async () => {
      try {
        await api.trackAction.invoke('addQueue', { queue: false, trackIds: sortedSongs.map(t => t.id) });
        toast(`已将 ${ar.name} 的 ${sortedSongs.length} 首歌曲加入播放队列`);
      } catch (err) { toast(err?.message || '添加失败'); }
    });
    $('kobo-ar-albums-multi')?.addEventListener('click', () => window.CelesteTrackMenu?.enterMultiSelect?.($('kobo-artist-albums-grid')));
    $('kobo-artist-songs-more')?.addEventListener('click', () => { state.songLimit += 200; renderArtistDetail(view, parts, isAA); observeTrackMetadata(view); });
  }

  // =========================================================================
  // 5. COLLECTIONS (favorites / ratings / recent / mostPlayed — Real browse RPC)
  // =========================================================================
  function sortBrowseTracks(list, key, asc) {
    const out = [...list];
    if (key === 'default') {
      if (!asc) out.reverse();
      return out;
    }
    const cmp = {
      title: (a, b) => coll.compare(a.title || '', b.title || ''),
      artist: (a, b) => coll.compare(a.artist || '', b.artist || ''),
      album: (a, b) => coll.compare(a.album || '', b.album || ''),
      duration: (a, b) => (Number(a.duration) || 0) - (Number(b.duration) || 0),
      rating: (a, b) => trackRating(a) - trackRating(b),
      playCount: (a, b) => trackPlayCount(a) - trackPlayCount(b),
      lastPlayed: (a, b) => String(trackLastPlayed(a)).localeCompare(String(trackLastPlayed(b)))
    }[key] || ((a, b) => coll.compare(a.title || '', b.title || ''));
    out.sort((a, b) => (cmp(a, b) || coll.compare(a.title || '', b.title || '')) * (asc ? 1 : -1));
    return out;
  }

  function renderCollectionContent(view, kind) {
    const metaMap = {
      favorites: ['YOUR COLLECTION', '我喜欢的音乐', '把喜欢的声音，留在身边。', '点亮歌曲旁的爱心，就能在这里找到它。'],
      ratings: ['YOUR COLLECTION', '评分', '那些值得留下记号的音乐。', '为喜欢的曲目打星后即可在此按星级筛选。'],
      recent: ['YOUR COLLECTION', '最近播放', '重逢那些刚刚打动你的旋律。', '开始播放后，这里会记录最近听过的歌曲。'],
      mostPlayed: ['YOUR COLLECTION', '播放最多', '时间替你留下的偏爱。', '听得越多，越能看见自己的偏爱。']
    };
    const [eb, title, desc, emptyMsg] = metaMap[kind];
    setCrumbs([{ label: '主页', route: 'home' }, { label: title }]);

    let list = api.getLibrary().filter(t => matchQuery([t.title, t.artist, t.album]));
    if (kind === 'favorites') list = list.filter(t => isTrackFav(t));
    if (kind === 'ratings' && state.ratingFilter >= 0) list = list.filter(t => trackRating(t) === state.ratingFilter);
    if (kind === 'recent') list = list.filter(t => trackLastPlayed(t)).sort((a, b) => String(trackLastPlayed(b)).localeCompare(String(trackLastPlayed(a))));
    if (kind === 'mostPlayed') list = list.filter(t => trackPlayCount(t) > 0).sort((a, b) => trackPlayCount(b) - trackPlayCount(a));

    list = sortBrowseTracks(list, state.browseSort, state.browseAsc);
    const visible = list.slice(0, state.browseLimit);
    const st = api.getState();

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">${eb}</p>
          <h1>${title}</h1>
          <p class="meta"><span class="mono">${list.length.toLocaleString('zh-CN')}</span> 首歌曲<span class="dot"></span>${desc}</p>
        </div>
        <div class="actions">
          <button type="button" class="btn primary" id="kobo-col-play" ${list.length ? '' : 'disabled'}>${I('play')}播放全部</button>
          ${sortSelectHtml('browse', [
            ['default', '默认顺序'], ['title', '名称'], ['artist', '艺术家'], ['album', '专辑'],
            ['duration', '时长'], ['rating', '评分'], ['playCount', '播放次数'], ['lastPlayed', '最近播放时间']
          ], state.browseSort)}
          ${dirBtnHtml('browse', state.browseAsc)}
          <button type="button" class="btn" id="kobo-col-refresh">${I('refresh')}刷新</button>
        </div>
      </div>
      ${kind === 'ratings' ? `
        <div class="filter-strip">
          ${[[-1, '全部'], [0, '未评分'], [1, '★'], [2, '★★'], [3, '★★★'], [4, '★★★★'], [5, '★★★★★']]
            .map(([v, l]) => `<button type="button" class="fchip ${state.ratingFilter === v ? 'on' : ''}" data-rfilter="${v}">${l}</button>`).join('')}
        </div>` : ''}
      ${visible.length ? `
        <div class="table-card prows" data-scope-kind="tracks">
          <div class="thead"><span style="text-align:center">#</span><span></span><span>歌曲 / 艺术家</span><span>专辑</span><span>评分</span><span class="r">${kind === 'recent' ? '最近播放' : '播放次数'}</span><span></span><span class="r">时长</span></div>
          ${visible.map((t, i) => `
            <div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" tabindex="0">
              <span class="n" data-play="${esc(t.id)}">${numCell(t.id, i + 1)}</span>
              ${getCoverHtml(t.coverUrl, t.album || t.title)}
              <div class="ell"><div class="tt ell">${esc(t.title)}</div><div class="tsub ell">${esc(t.artist || '未知艺术家')}</div></div>
              <div class="ts link ell" ${t._koboAlbumId ? `data-go="album/${encodeURIComponent(t._koboAlbumId)}"` : ''}>${esc(t.album || '未知专辑')}</div>
              ${starsWidgetHtml(t)}
              <div class="dur r">${kind === 'recent' ? esc(formatDateShort(trackLastPlayed(t))) : trackPlayCount(t) + ' 次'}</div>
              <button type="button" class="fav-btn ${isTrackFav(t) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
              <div class="dur r">${mmss(t.duration)}</div>
            </div>`).join('')}
        </div>
        ${list.length > state.browseLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-col-more">加载更多（已显示 ${visible.length} / ${list.length}）</button></div>` : ''}
      ` : `<div class="k-empty">${!isBrowseLoaded() && api.isLive() ? '正在读取曲库统计…' : emptyMsg}</div>`}
    </section>`;

    $('kobo-col-play')?.addEventListener('click', () => api.playback.playAll(list.map(t => t.id)));
    $('kobo-col-refresh')?.addEventListener('click', async () => {
      try { await syncBrowseCache(true); renderCollectionContent(view, kind); toast('已刷新'); }
      catch (err) { toast(err?.message || '刷新失败'); }
    });
    $('kobo-col-more')?.addEventListener('click', () => { state.browseLimit += 200; renderCollectionContent(view, kind); });
    view.querySelectorAll('[data-rfilter]').forEach(b => b.addEventListener('click', () => {
      state.ratingFilter = Number(b.dataset.rfilter);
      state.browseLimit = 200;
      renderCollectionContent(view, kind);
    }));
  }

  function renderCollection(view, kind) {
    renderCollectionContent(view, kind);
    if (api.isLive()) {
      syncBrowseCache(!isBrowseLoaded()).then(() => {
        if (state.route === kind) renderCollectionContent(view, kind);
      }).catch(err => toast(err?.message || '读取失败'));
    }
  }

  // =========================================================================
  // 6. PLAYLISTS & PLAYLIST DETAIL (Real browse RPC + Context Menu)
  // =========================================================================
  async function runPlaylistAction(view, operation, name, stayDetail = false) {
    if (!api.isLive()) { toast('请在桌面播放器中使用此功能'); return; }
    try {
      const snap = await api.browse.playlistAction(operation, name);
      if (snap) applyBrowseSnapshot(snap);
      if (operation === 'queuePlaylist') toast('已添加至播放队列');
      else if (operation === 'exportPlaylist') toast('导出完成');
      renderCurrentRoute(false);
    } catch (err) {
      toast(err?.message || '操作失败');
    }
  }

  function renderPlaylistsContent(view) {
    setCrumbs([{ label: '主页', route: 'home' }, { label: '播放列表' }]);
    const playlists = getBrowsePlaylists()
      .filter(p => matchQuery([p.name]))
      .sort((a, b) => coll.compare(a.name || '', b.name || '') * (state.browseAsc ? 1 : -1));
    const tMap = getTrackMap();

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">YOUR COLLECTION</p>
          <h1>播放列表</h1>
          <p class="meta"><span class="mono">${playlists.length}</span> 个播放列表<span class="dot"></span>支持 M3U8 导入导出与 CUE 分轨</p>
        </div>
        <div class="actions">
          <form class="create" id="kobo-pl-create"><input id="kobo-pl-name" placeholder="新播放列表名称" maxlength="120" autocomplete="off"><button type="submit" class="btn primary">${I('plus')}创建播放列表</button></form>
          <button type="button" class="btn" data-pl-op="importM3u">导入播放列表…</button>
          <button type="button" class="btn" data-pl-op="openCue">打开 CUE…</button>
          <button type="button" class="btn" id="kobo-pl-refresh">${I('refresh')}刷新</button>
        </div>
      </div>
      ${playlists.length ? `
        <div class="pgrid" id="kobo-pl-grid">
          ${playlists.map(p => {
            const dur = (p.trackIds || []).reduce((s, id) => s + (Number(tMap.get(String(id))?.duration) || 0), 0);
            return `<div class="pcard" data-playlist-name="${esc(p.name)}" data-go="playlist/${encodeURIComponent(p.name)}">
              <div style="position:relative">${playlistCoverHtml(p)}<button type="button" class="fab" data-pl-play="${esc(p.name)}" title="播放该列表">${I('play')}</button></div>
              <h3 class="ell" title="${esc(p.name)}">${esc(p.name)}</h3>
              <p>${(p.trackIds || []).length} 首歌曲${dur ? ' · ' + hm(dur) : ''}${p.missingCount ? ` · ${p.missingCount} 未入库` : ''}</p>
            </div>`;
          }).join('')}
        </div>
      ` : `<div class="k-empty">${!isBrowseLoaded() && api.isLive() ? '正在读取播放列表…' : '还没有播放列表，输入名称创建一个或导入 M3U8 / CUE。'}</div>`}
    </section>`;

    $('kobo-pl-create')?.addEventListener('submit', async e => {
      e.preventDefault();
      const input = $('kobo-pl-name');
      const name = input?.value.trim();
      if (!name) return;
      try {
        const snap = await api.browse.createPlaylist(name);
        if (snap) applyBrowseSnapshot(snap);
        if (input) input.value = '';
        renderPlaylistsContent(view);
        toast(`已创建播放列表「${name}」`);
      } catch (err) { toast(err?.message || '创建失败'); }
    });

    $('kobo-pl-refresh')?.addEventListener('click', async () => {
      try { await syncBrowseCache(true); renderPlaylistsContent(view); toast('已刷新播放列表'); }
      catch (err) { toast(err?.message || '刷新失败'); }
    });

    view.querySelectorAll('[data-pl-op]').forEach(btn => {
      btn.addEventListener('click', () => runPlaylistAction(view, btn.dataset.plOp));
    });
    view.querySelectorAll('[data-pl-play]').forEach(btn => {
      btn.addEventListener('click', e => {
        e.stopPropagation();
        runPlaylistAction(view, 'playPlaylist', btn.dataset.plPlay);
      });
    });

    $('kobo-pl-grid')?.addEventListener('contextmenu', e => {
      const card = e.target.closest('[data-playlist-name]');
      if (!card) return;
      e.preventDefault();
      window.CelesteTrackMenu?.playlist?.(e, card.dataset.playlistName, (op, name) => runPlaylistAction(view, op, name));
    });
  }

  function renderPlaylists(view) {
    renderPlaylistsContent(view);
    if (api.isLive()) {
      syncBrowseCache(!isBrowseLoaded()).then(() => {
        if (state.route === 'playlists') renderPlaylistsContent(view);
      }).catch(() => {});
    }
  }

  function renderPlaylistDetailContent(view, name) {
    const pl = getBrowsePlaylists().find(p => p.name === name);
    setCrumbs([{ label: '主页', route: 'home' }, { label: '播放列表', route: 'playlists' }, { label: pl?.name || name }]);
    if (!pl) {
      view.innerHTML = `<section class="k-page"><div class="k-empty">${!isBrowseLoaded() && api.isLive() ? '正在读取播放列表…' : '未找到该播放列表。'}</div></section>`;
      return;
    }

    const tMap = getTrackMap();
    let list = (pl.trackIds || []).map(id => tMap.get(String(id))).filter(Boolean).filter(t => matchQuery([t.title, t.artist, t.album]));
    list = sortBrowseTracks(list, state.browseSort, state.browseAsc);
    const total = list.reduce((s, t) => s + (Number(t.duration) || 0), 0);
    const visible = list.slice(0, state.browseLimit);
    const st = api.getState();

    view.innerHTML = `<section class="k-page">
      <div class="hero">
        ${playlistCoverHtml(pl)}
        <div>
          <p class="k-eyebrow">PLAYLIST DETAIL</p>
          <h1>${esc(pl.name)}</h1>
          <div class="facts"><span>${I('music')}${list.length} 首歌曲</span><span>${I('clock')}${hm(total)}</span></div>
          ${pl.missingCount ? `<p class="k-status-note" style="margin-top:6px">${pl.missingCount} 个文件未加入曲库，未在下方显示；播放该列表时仍会读取其中存在的文件。</p>` : ''}
          <div class="actions" style="justify-content:flex-start;margin-top:12px">
            <button type="button" class="btn primary" data-pl-op="playPlaylist" ${list.length || pl.missingCount ? '' : 'disabled'}>${I('play')}播放该列表</button>
            <button type="button" class="btn" data-pl-op="queuePlaylist">添加至播放队列</button>
            <button type="button" class="btn" data-pl-op="copyPlaylist">添加到播放列表</button>
            <button type="button" class="btn" data-pl-op="exportPlaylist">导出播放列表</button>
            <button type="button" class="btn" data-pl-op="setCover">设置封面…</button>
            <button type="button" class="btn" data-pl-op="searchCover">从网络搜索封面…</button>
            <button type="button" class="btn" data-pl-op="resetCover">恢复首曲封面</button>
          </div>
        </div>
      </div>

      <div class="block-bar">
        <div class="block-title"><h2>列表曲目</h2><small>${list.length} TRACKS</small></div>
        <div class="actions">
          ${sortSelectHtml('browse', [
            ['default', '默认顺序'], ['title', '名称'], ['artist', '艺术家'],
            ['album', '专辑'], ['duration', '时长'], ['rating', '评分']
          ], state.browseSort)}
          ${dirBtnHtml('browse', state.browseAsc)}
        </div>
      </div>

      ${visible.length ? `
        <div class="table-card prows" data-scope-kind="tracks">
          <div class="thead"><span style="text-align:center">#</span><span></span><span>歌曲 / 艺术家</span><span>专辑</span><span>评分</span><span class="r">播放次数</span><span></span><span class="r">时长</span></div>
          ${visible.map((t, i) => `
            <div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" tabindex="0">
              <span class="n" data-play="${esc(t.id)}">${numCell(t.id, i + 1)}</span>
              ${getCoverHtml(t.coverUrl, t.album || t.title)}
              <div class="ell"><div class="tt ell">${esc(t.title)}</div><div class="tsub ell">${esc(t.artist || '未知艺术家')}</div></div>
              <div class="ts link ell" ${t._koboAlbumId ? `data-go="album/${encodeURIComponent(t._koboAlbumId)}"` : ''}>${esc(t.album || '未知专辑')}</div>
              ${starsWidgetHtml(t)}
              <div class="dur r">${trackPlayCount(t)} 次</div>
              <button type="button" class="fav-btn ${isTrackFav(t) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
              <div class="dur r">${mmss(t.duration)}</div>
            </div>`).join('')}
        </div>
        ${list.length > state.browseLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-pld-more">加载更多（已显示 ${visible.length} / ${list.length}）</button></div>` : ''}
      ` : '<div class="k-empty">这个播放列表还没有歌曲。</div>'}
    </section>`;

    view.querySelectorAll('[data-pl-op]').forEach(btn => {
      btn.addEventListener('click', () => runPlaylistAction(view, btn.dataset.plOp, pl.name, true));
    });
    $('kobo-pld-more')?.addEventListener('click', () => { state.browseLimit += 200; renderPlaylistDetailContent(view, name); });
  }

  function renderPlaylistDetail(view, parts) {
    const name = parts[0] || '';
    renderPlaylistDetailContent(view, name);
    if (api.isLive() && !isBrowseLoaded()) {
      syncBrowseCache(true).then(() => {
        if (state.route.startsWith('playlist/')) renderPlaylistDetailContent(view, name);
      }).catch(() => {});
    }
  }

  // =========================================================================
  // 7. FOLDERS PAGE (100% Real OS Directory Tree via api.folders)
  // =========================================================================
  async function loadFolderRoots(operation = 'roots') {
    if (!api.isLive()) return;
    const token = ++folderEpoch;
    folderState.loadingRoots = true;
    folderState.status = '正在读取目录…';
    try {
      const res = await (operation === 'add' ? api.folders.add() : api.folders.roots());
      if (token !== folderEpoch) return;
      folderState.roots = Array.isArray(res?.nodes) ? res.nodes : [];
      folderState.rootCount = res?.rootCount || folderState.roots.length;
      folderState.totalTracks = res?.total || api.getLibrary().length;
      folderState.expanded.clear();
      folderState.children.clear();
      folderState.loadedOnce = true;
      folderState.status = '';
      if (folderState.roots.length && !folderState.current) {
        selectFolderNode(folderState.roots[0]);
      }
    } catch (err) {
      if (token === folderEpoch) folderState.status = err?.message || '读取目录失败';
    } finally {
      if (token === folderEpoch) {
        folderState.loadingRoots = false;
        if (state.route === 'folders') renderFoldersContent($('kobo-page-view'));
      }
    }
  }

  async function toggleFolderExpand(node) {
    if (!node?.folder) return;
    if (folderState.expanded.has(node.id)) {
      folderState.expanded.delete(node.id);
      if (state.route === 'folders') renderFoldersContent($('kobo-page-view'));
      return;
    }
    folderState.expanded.add(node.id);
    if (!folderState.children.has(node.id) && api.isLive()) {
      try {
        const res = await api.folders.children(node.id);
        folderState.children.set(node.id, Array.isArray(res?.nodes) ? res.nodes : []);
      } catch (err) { toast(err?.message || '读取子目录失败'); }
    }
    if (state.route === 'folders') renderFoldersContent($('kobo-page-view'));
  }

  async function selectFolderNode(node) {
    if (!node) return;
    folderState.current = node;
    folderState.tracks = [];
    folderState.loadingSongs = true;
    state.folderLimit = 200;
    if (state.route === 'folders') renderFoldersContent($('kobo-page-view'));
    if (!api.isLive()) {
      folderState.loadingSongs = false;
      return;
    }
    try {
      const [songsRes, childRes] = await Promise.all([
        api.folders.songs(node.id),
        node.folder && !folderState.children.has(node.id) ? api.folders.children(node.id).catch(() => null) : Promise.resolve(null)
      ]);
      if (folderState.current?.id !== node.id) return;
      folderState.tracks = Array.isArray(songsRes?.tracks) ? songsRes.tracks : [];
      if (childRes && Array.isArray(childRes.nodes)) folderState.children.set(node.id, childRes.nodes);
    } catch (err) {
      folderState.status = err?.message || '读取文件夹歌曲失败';
    } finally {
      if (folderState.current?.id === node.id) {
        folderState.loadingSongs = false;
        if (state.route === 'folders') {
          const view = $('kobo-page-view');
          renderFoldersContent(view);
          observeTrackMetadata(view);
        }
      }
    }
  }

  function findFolderNode(id, list = folderState.roots) {
    for (const n of list) {
      if (n.id === id) return n;
      const kids = folderState.children.get(n.id);
      if (kids) {
        const hit = findFolderNode(id, kids);
        if (hit) return hit;
      }
    }
    return null;
  }

  function renderFolderTreeNodes(nodes, depth) {
    return nodes.map(n => {
      const isCur = folderState.current?.id === n.id;
      const open = folderState.expanded.has(n.id);
      const kids = folderState.children.get(n.id) || [];
      let html = `<div class="tn ${isCur ? 'on' : ''}" role="treeitem" style="padding-left:${8 + depth * 14}px" data-folder-id="${esc(n.id)}">
        ${n.folder ? `<svg class="i chev ${open ? 'open' : ''}" data-ftoggle="${esc(n.id)}"><use href="#ki-right"/></svg>` : '<span class="sp"></span>'}
        <svg class="i fi"><use href="#ki-${depth === 0 ? 'drive' : (n.folder ? 'folder' : 'music')}"/></svg>
        <span class="ell" title="${esc(n.path || n.name)}">${esc(n.name)}</span>
      </div>`;
      if (n.folder && open && kids.length) {
        html += renderFolderTreeNodes(kids.filter(k => k.folder), depth + 1);
      }
      return html;
    }).join('');
  }

  function renderFoldersContent(view) {
    if (!view) return;
    setCrumbs([{ label: '主页', route: 'home' }, { label: '文件夹' }]);
    const cur = folderState.current;
    const subs = cur ? (folderState.children.get(cur.id) || []).filter(k => k.folder) : [];
    const filtered = folderState.tracks.filter(t => matchQuery([t.title, t.artist, t.album]));
    const visible = filtered.slice(0, state.folderLimit);
    const st = api.getState();
    const pathParts = cur?.path ? String(cur.path).replaceAll('\\', '/').split('/').filter(Boolean) : [];

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">YOUR COLLECTION</p>
          <h1>文件夹</h1>
          <p class="meta"><span class="mono">${folderState.rootCount}</span> 个来源目录<span class="dot"></span><span class="mono">${folderState.totalTracks.toLocaleString('zh-CN')}</span> 首歌曲</p>
        </div>
        <div class="actions">
          <button type="button" class="btn primary" id="kobo-folder-play" ${cur ? '' : 'disabled'}>${I('play')}播放该文件夹</button>
          <button type="button" class="btn" id="kobo-folder-queue" ${cur ? '' : 'disabled'}>${I('queue')}添加至播放队列</button>
        </div>
      </div>

      <div class="fwrap">
        <aside class="tree" id="kobo-folder-tree" role="tree">
          <div class="tree-head"><h4>媒体库 · ROOTS</h4><button type="button" class="btn ghost" id="kobo-folder-refresh" style="height:24px;padding:0 8px;font-size:11px">刷新</button></div>
          <button type="button" class="btn tree-add" id="kobo-folder-add">${I('plus')}添加文件夹</button>
          ${folderState.roots.length
            ? renderFolderTreeNodes(folderState.roots, 0)
            : `<p class="k-status-note" style="padding:10px 6px">${esc(folderState.status || (folderState.loadingRoots ? '正在读取目录…' : '尚未添加音乐文件夹'))}</p>`}
        </aside>

        <div>
          <div class="pathbar">${I('drive')}${pathParts.length
            ? pathParts.map((seg, i) => i === pathParts.length - 1 ? `<b>${esc(seg)}</b>` : `<span>${esc(seg)}</span><span>/</span>`).join('')
            : '<span>选择左侧目录查看歌曲</span>'}</div>

          ${subs.length ? `
            <div class="sec-h"><div><h2 style="font-size:16px">子文件夹</h2><span class="sub">${subs.length} FOLDERS</span></div></div>
            <div class="fgrid">${subs.map(sf => `
              <button type="button" class="fcard" data-folder-open="${esc(sf.id)}">
                <span class="ficon">${I('folder')}</span>
                <span class="ell"><strong class="ell">${esc(sf.name)}</strong><small class="ell">${esc(sf.path || '')}</small></span>
              </button>`).join('')}</div>` : ''}

          <div class="sec-h"><div><h2 style="font-size:16px">${esc(cur?.name || '文件夹曲目')}</h2><span class="sub">${folderState.loadingSongs ? '正在读取…' : `${filtered.length} 首歌曲`}</span></div></div>

          ${visible.length ? `
            <div class="table-card frows" data-scope-kind="tracks">
              <div class="thead"><span style="text-align:center">#</span><span></span><span>标题</span><span>艺术家</span><span>采样规格</span><span></span><span class="r">时长</span></div>
              ${visible.map((t, i) => {
                const libTrack = getTrackMap().get(String(t.id)) || t;
                return `<div class="trow ${t.id === st.trackId ? 'playing' : ''}" data-track-id="${esc(t.id)}" data-folder-track="1" tabindex="0">
                  <span class="n" data-play="${esc(t.id)}">${numCell(t.id, i + 1)}</span>
                  ${getCoverHtml(libTrack.coverUrl || t.coverUrl, t.album || t.title)}
                  <div class="ell"><div class="tt ell">${esc(t.title)}</div><div class="tsub ell">${esc(t.album || '')}</div></div>
                  <div class="ts link ell" data-go="artist/${encodeURIComponent(t.artist || '未知艺术家')}">${esc(t.artist || '未知艺术家')}</div>
                  <div class="q">${getQualityChipsHtml(libTrack)}</div>
                  <button type="button" class="fav-btn ${isTrackFav(libTrack) ? 'on' : ''}" data-fav="${esc(t.id)}" title="喜欢">${I('heart')}</button>
                  <div class="dur r">${mmss(t.duration)}</div>
                </div>`;
              }).join('')}
            </div>
            ${filtered.length > state.folderLimit ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-folder-more">加载更多（已显示 ${visible.length} / ${filtered.length}）</button></div>` : ''}
          ` : `<div class="k-empty">${folderState.loadingSongs ? '正在读取目录曲目…' : '当前目录没有音频文件。'}</div>`}
        </div>
      </div>
    </section>`;

    $('kobo-folder-refresh')?.addEventListener('click', () => loadFolderRoots('roots'));
    $('kobo-folder-add')?.addEventListener('click', () => loadFolderRoots('add'));
    $('kobo-folder-play')?.addEventListener('click', async () => {
      if (!cur) return;
      try { await api.folders.play(cur.id); toast('已开始播放该文件夹'); }
      catch (err) { toast(err?.message || '播放失败'); }
    });
    $('kobo-folder-queue')?.addEventListener('click', async () => {
      if (!cur) return;
      try { await api.folders.queue(cur.id); toast('已添加至播放队列'); }
      catch (err) { toast(err?.message || '加入队列失败'); }
    });
    $('kobo-folder-more')?.addEventListener('click', () => { state.folderLimit += 200; renderFoldersContent(view); observeTrackMetadata(view); });

    view.querySelectorAll('[data-ftoggle]').forEach(el => {
      el.addEventListener('click', e => {
        e.stopPropagation();
        const node = findFolderNode(el.dataset.ftoggle);
        if (node) toggleFolderExpand(node);
      });
    });
    view.querySelectorAll('[data-folder-id]').forEach(el => {
      el.addEventListener('click', () => {
        const node = findFolderNode(el.dataset.folderId);
        if (node) {
          if (node.folder && !folderState.expanded.has(node.id)) toggleFolderExpand(node);
          selectFolderNode(node);
        }
      });
      el.addEventListener('contextmenu', e => {
        e.preventDefault();
        const node = findFolderNode(el.dataset.folderId);
        if (!node) return;
        window.CelesteTrackMenu?.folder?.(e, node, async (op, item) => {
          try {
            await (op === 'queue' ? api.folders.queue(item.id) : api.folders.play(item.id));
            toast(op === 'queue' ? '已添加至播放队列' : '已开始播放');
          } catch (err) { toast(err?.message || '操作失败'); }
        });
      });
    });
    view.querySelectorAll('[data-folder-open]').forEach(el => {
      el.addEventListener('click', () => {
        const node = findFolderNode(el.dataset.folderOpen);
        if (node) {
          if (cur) folderState.expanded.add(cur.id);
          selectFolderNode(node);
        }
      });
    });
  }

  function renderFolders(view) {
    renderFoldersContent(view);
    if (api.isLive() && !folderState.loadedOnce) loadFolderRoots('roots');
  }

  // =========================================================================
  // 8. PLAY QUEUE PAGE (Real api.queue + Drag-Drop Reorder + Search + Locate)
  // =========================================================================
  async function loadQueueData(append = false) {
    if (!api.isLive() || queueState.moving) return;
    const token = ++queueEpoch;
    queueState.loading = true;
    try {
      const offset = append ? queueState.tracks.length : 0;
      const res = await api.queue.get(offset);
      if (token !== queueEpoch) return;
      if (append && res.revision === queueState.revision) {
        queueState.tracks = [...queueState.tracks, ...(res.tracks || [])];
      } else {
        queueState.tracks = Array.isArray(res?.tracks) ? res.tracks : [];
      }
      queueState.revision = res?.revision ?? 0;
      queueState.total = res?.total ?? queueState.tracks.length;
      queueState.currentIndex = res?.currentIndex ?? -1;
      queueState.status = '';
    } catch (err) {
      if (token === queueEpoch) queueState.status = err?.message || '读取队列失败';
    } finally {
      if (token === queueEpoch) {
        queueState.loading = false;
        if (state.route === 'queue') {
          const view = $('kobo-page-view');
          renderQueueContent(view);
          observeTrackMetadata(view);
        }
      }
    }
  }

  async function moveQueueItem(from, to, rev, trackId) {
    if (queueState.moving || from === to) return;
    queueState.moving = true;
    try {
      await api.queue.move(from, to, rev, trackId);
      toast('已调整队列顺序');
    } catch (err) {
      toast(err?.message || '移动失败');
    } finally {
      queueState.moving = false;
      await loadQueueData(false);
    }
  }

  function renderQueueContent(view) {
    if (!view) return;
    setCrumbs([{ label: '主页', route: 'home' }, { label: '播放队列' }]);
    const st = api.getState();
    const tMap = getTrackMap();
    const list = queueState.tracks;
    const ci = queueState.currentIndex;
    const curItem = (ci >= 0 && list.find(t => t.index === ci)) || null;
    const prevItem = ci > 0 ? list.find(t => t.index === ci - 1) : null;
    const nextItem = ci >= 0 ? list.find(t => t.index === ci + 1) : null;
    const totalDur = list.reduce((s, t) => s + (Number(t.duration) || 0), 0);
    const dur = Number(st.duration) || 0;
    const pos = Math.max(0, Math.min(dur || Infinity, Number(st.position) || 0));
    const qFilter = (state.queueQuery || state.query || '').trim().toLowerCase();
    const filtered = qFilter ? list.filter(t => matchQuery([t.title, t.artist, t.album], qFilter)) : list;
    const orders = Object.entries(ORDER_NAMES);

    view.innerHTML = `<section class="k-page">
      <div class="ph">
        <div>
          <p class="k-eyebrow">UP NEXT</p>
          <h1>播放队列</h1>
          <p class="meta"><span class="mono">${queueState.total.toLocaleString('zh-CN')}</span> 首待播<span class="dot"></span>${hm(totalDur)}${ci >= 0 ? `<span class="dot"></span>当前第 <span class="mono">${ci + 1}</span> 首` : ''}</p>
        </div>
        <div class="actions">
          <label class="k-inline-search">${I('search')}<input id="kobo-queue-search" type="search" value="${esc(state.queueQuery)}" placeholder="搜索队列"></label>
          <button type="button" class="btn" id="kobo-q-locate" ${ci >= 0 ? '' : 'disabled'}>${I('locate')}定位当前</button>
          <button type="button" class="btn" id="kobo-q-refresh">${I('refresh')}刷新</button>
        </div>
      </div>

      <section class="q-topdeck" aria-label="正在播放与相邻曲目">
        <button type="button" class="q-neigh" id="kobo-q-prev" ${prevItem || st.trackId ? '' : 'disabled'}>
          <span class="k-eyebrow">PREVIOUS · 上一首</span>
          <div class="q-neigh-row">
            ${getCoverHtml(prevItem?.coverUrl || tMap.get(String(prevItem?.id))?.coverUrl || '', prevItem?.title || 'prev')}
            <div class="ell"><strong class="ell">${esc(prevItem?.title || '无上一首')}</strong><small class="ell">${esc(prevItem?.artist || '')}</small></div>
          </div>
        </button>

        <div class="q-center">
          <div data-go="now" title="打开播放详情" style="cursor:pointer">${getCoverHtml(st.coverUrl || curItem?.coverUrl || '', st.title || 'now')}</div>
          <div class="ell">
            <div class="q-center-top">
              <div class="ell">
                <span class="k-eyebrow">${st.playing ? EQ_HTML : ''} NOW PLAYING</span>
                <h2 class="ell">${esc(st.title || '未在播放')}</h2>
                <p class="ell">${esc([st.artist, st.album, formatOutputSpec(st)].filter(Boolean).join(' · '))}</p>
              </div>
              <div style="display:flex;gap:6px;align-items:center">
                <button type="button" class="ib ${st.favorite ? 'on' : ''}" id="kobo-q-fav" title="喜欢当前歌曲">${I('heart')}</button>
                <button type="button" class="btn" data-go="now">播放详情</button>
              </div>
            </div>
            <div class="prog" style="margin-top:10px">
              <span id="kobo-q-pos">${mmss(pos)}</span>
              <div class="bar" id="kobo-q-seek"><i id="kobo-q-bar" style="--p:${dur ? ((pos / dur) * 100).toFixed(2) : 0}%"></i></div>
              <span id="kobo-q-dur">${mmss(dur)}</span>
            </div>
          </div>
        </div>

        <button type="button" class="q-neigh" id="kobo-q-next" ${nextItem || st.trackId ? '' : 'disabled'}>
          <span class="k-eyebrow">NEXT UP · 下一首</span>
          <div class="q-neigh-row">
            ${getCoverHtml(nextItem?.coverUrl || tMap.get(String(nextItem?.id))?.coverUrl || '', nextItem?.title || 'next')}
            <div class="ell"><strong class="ell">${esc(st.playbackOrder === 'Random' ? '随机模式由引擎决定' : (nextItem?.title || '队列末尾'))}</strong><small class="ell">${esc(st.playbackOrder === 'Random' ? '点击切换下一首' : (nextItem?.artist || ''))}</small></div>
          </div>
        </button>
      </section>

      <div class="block-bar">
        <div class="block-title"><h2>接下来播放</h2><small>${qFilter ? `匹配 ${filtered.length} 首 · 拖动排序需清空筛选` : '拖动调整顺序 · Alt + ↑/↓ 移动 · 双击播放'}</small></div>
        <div class="seg" role="group" aria-label="播放顺序">
          ${orders.map(([k, l]) => `<button type="button" class="${st.playbackOrder === k ? 'on' : ''}" data-qorder="${k}">${l}</button>`).join('')}
        </div>
      </div>

      ${filtered.length ? `
        <div class="table-card qrows" id="kobo-queue-list" data-scope-kind="queue">
          <div class="thead"><span></span><span></span><span>标题</span><span>专辑</span><span>规格</span><span class="r">时长</span><span></span></div>
          ${filtered.map(t => {
            const libT = tMap.get(String(t.id)) || t;
            const isCur = t.index === ci;
            return `<div class="trow ${t.index < ci ? 'played' : ''} ${isCur ? 'playing' : ''}"
                data-track-id="${esc(t.id)}" data-queue-index="${t.index}" data-queue-revision="${queueState.revision}"
                ${isCur ? 'id="kobo-q-cur"' : ''} ${qFilter ? '' : 'draggable="true"'} tabindex="0">
              <span class="grip">${isCur && st.playing ? EQ_HTML : I('grip')}</span>
              ${getCoverHtml(t.coverUrl || libT.coverUrl, t.album || t.title)}
              <div class="ell"><div class="tt ell">${esc(t.title)}${isCur ? '<span class="nowtag">PLAYING</span>' : ''}</div><div class="tsub ell">${esc(t.artist || '未知艺术家')}</div></div>
              <div class="ts link ell" ${libT._koboAlbumId ? `data-go="album/${encodeURIComponent(libT._koboAlbumId)}"` : ''}>${esc(t.album || libT.album || '')}</div>
              <div class="q">${getQualityChipsHtml(libT)}</div>
              <div class="dur r">${mmss(t.duration)}</div>
              <button type="button" class="x" data-qrm-idx="${t.index}" data-qrm-id="${esc(t.id)}" title="从队列移出">${I('close')}</button>
            </div>`;
          }).join('')}
        </div>
        ${list.length < queueState.total ? `<div class="k-load-more-wrap"><button type="button" class="btn" id="kobo-q-more">加载更多（已加载 ${list.length} / ${queueState.total}）</button></div>` : ''}
      ` : `<div class="k-empty">${queueState.loading ? '正在读取播放队列…' : (queueState.status || '播放队列为空。')}</div>`}
    </section>`;

    // Bind Queue actions
    $('kobo-q-prev')?.addEventListener('click', () => api.playback.previous());
    $('kobo-q-next')?.addEventListener('click', () => api.playback.next());
    $('kobo-q-fav')?.addEventListener('click', () => api.playback.favoriteCurrent());
    $('kobo-q-refresh')?.addEventListener('click', () => loadQueueData(false));
    $('kobo-q-more')?.addEventListener('click', () => loadQueueData(true));
    $('kobo-q-locate')?.addEventListener('click', () => {
      const el = $('kobo-q-cur');
      if (el) el.scrollIntoView({ behavior: 'smooth', block: 'center' });
      else toast('当前曲目尚未加载到视野内，可点击加载更多');
    });

    const qSearch = $('kobo-queue-search');
    if (qSearch) {
      qSearch.addEventListener('input', () => {
        state.queueQuery = qSearch.value;
        const posSel = qSearch.selectionStart;
        renderQueueContent(view);
        const again = $('kobo-queue-search');
        if (again) { again.focus(); again.setSelectionRange(posSel, posSel); }
      });
    }

    bindSeekBar(
      $('kobo-q-seek'),
      ratio => {
        const d = Number(api.getState().duration) || 0;
        const pEl = $('kobo-q-pos'); if (pEl) pEl.textContent = mmss(ratio * d);
        const bEl = $('kobo-q-bar'); if (bEl) bEl.style.setProperty('--p', (ratio * 100).toFixed(2) + '%');
      },
      ratio => {
        const d = Number(api.getState().duration) || 0;
        if (d > 0) api.playback.seek(ratio * d);
      }
    );

    view.querySelectorAll('[data-qorder]').forEach(btn => {
      btn.addEventListener('click', () => api.playback.setPlaybackOrder(btn.dataset.qorder));
    });

    view.querySelectorAll('[data-qrm-idx]').forEach(btn => {
      btn.addEventListener('click', async e => {
        e.stopPropagation();
        try {
          await api.trackAction.invoke('removeQueue', {
            queue: true,
            revision: queueState.revision,
            entries: [{ index: Number(btn.dataset.qrmIdx), trackId: btn.dataset.qrmId }]
          });
          await loadQueueData(false);
        } catch (err) { toast(err?.message || '移出失败'); }
      });
    });

    // Real HTML5 Drag-and-Drop + Alt+Arrow Reorder + Double-click Play
    const qListEl = $('kobo-queue-list');
    if (qListEl) {
      const clearDrag = () => {
        queueState.drag = null;
        qListEl.querySelectorAll('.trow').forEach(r => r.classList.remove('is-dragging', 'drop-before', 'drop-after'));
      };
      qListEl.querySelectorAll('.trow').forEach(row => {
        const idx = Number(row.dataset.queueIndex);
        const rev = Number(row.dataset.queueRevision);
        const tid = row.dataset.trackId;
        const playEntry = async () => {
          try { await api.queue.play(rev, idx, tid); await loadQueueData(false); }
          catch (err) { toast(err?.message || '播放失败'); }
        };
        row.addEventListener('dblclick', playEntry);
        row.addEventListener('keydown', e => {
          if (e.key === 'Enter') { e.preventDefault(); playEntry(); }
          else if (e.altKey && (e.key === 'ArrowUp' || e.key === 'ArrowDown') && !qFilter) {
            e.preventDefault();
            const to = idx + (e.key === 'ArrowUp' ? -1 : 1);
            if (to >= 0 && to < queueState.total) moveQueueItem(idx, to, rev, tid);
          }
        });
        if (!qFilter) {
          row.addEventListener('dragstart', e => {
            if (queueState.moving) { e.preventDefault(); return; }
            queueState.drag = { from: idx, rev, tid };
            e.dataTransfer.effectAllowed = 'move';
            e.dataTransfer.setData('text/plain', String(idx));
            row.classList.add('is-dragging');
          });
          row.addEventListener('dragover', e => {
            if (!queueState.drag || queueState.moving) return;
            e.preventDefault();
            e.dataTransfer.dropEffect = 'move';
            qListEl.querySelectorAll('.trow').forEach(r => r.classList.remove('drop-before', 'drop-after'));
            const rect = row.getBoundingClientRect();
            row.classList.add(e.clientY > rect.top + rect.height / 2 ? 'drop-after' : 'drop-before');
          });
          row.addEventListener('drop', e => {
            if (!queueState.drag) return;
            e.preventDefault();
            const { from, rev: dragRev, tid: dragTid } = queueState.drag;
            const rect = row.getBoundingClientRect();
            let to = idx + (e.clientY > rect.top + rect.height / 2 ? 1 : 0);
            if (from < to) to--;
            clearDrag();
            moveQueueItem(from, to, dragRev, dragTid);
          });
          row.addEventListener('dragend', clearDrag);
        }
      });
    }
  }

  function renderQueue(view) {
    renderQueueContent(view);
    loadQueueData(false);
  }

  core.onStateSync(st => {
    if (state.route !== 'queue') return;
    const dur = Number(st.duration) || 0;
    const pos = Math.max(0, Math.min(dur || Infinity, Number(st.position) || 0));
    const pEl = $('kobo-q-pos'); if (pEl) pEl.textContent = mmss(pos);
    const dEl = $('kobo-q-dur'); if (dEl) dEl.textContent = mmss(dur);
    const bEl = $('kobo-q-bar'); if (bEl) bEl.style.setProperty('--p', dur ? ((pos / dur) * 100).toFixed(2) + '%' : '0%');
    const fav = $('kobo-q-fav'); if (fav) fav.classList.toggle('on', !!st.favorite);
  });

  // =========================================================================
  // 9. NOW PLAYING SHEET (Real api.nowPlaying + Synced Bilingual Lyrics + Themes)
  // =========================================================================
  const npState = {
    trackId: '',
    lines: [],
    lyricState: 'idle',
    activeIdx: -1,
    userScrolled: false,
    epoch: 0
  };

  function getHdCoverUrl(rawUrl) {
    if (!rawUrl) return '';
    try {
      const u = new URL(rawUrl, location.href);
      if (u.hostname === 'celeste-cover.internal') u.searchParams.set('size', '768');
      return u.href;
    } catch { return rawUrl; }
  }

  function renderNowLyricsDom() {
    const box = $('kobo-np-lyrics');
    if (!box) return;
    if (npState.lyricState === 'loading') {
      box.innerHTML = '<p class="near" style="cursor:default">正在读取歌词…</p>';
      return;
    }
    if (!npState.lines.length) {
      const msg = npState.lyricState === 'offline' ? '浏览器预览模式暂未连接歌词服务' : '当前歌曲暂无同步歌词';
      box.innerHTML = `<p class="near" style="cursor:default">${msg}</p>`;
      return;
    }
    box.innerHTML = npState.lines.map((line, i) => `
      <p class="${line.tr ? 'tr' : ''}" data-lyr-idx="${i}" data-lyr-t="${Number(line.t) || 0}">${esc(line.text || '')}</p>
    `).join('');
    box.querySelectorAll('p[data-lyr-idx]').forEach(p => {
      p.addEventListener('click', () => {
        const t = Number(p.dataset.lyrT);
        if (Number.isFinite(t)) {
          npState.userScrolled = false;
          const pin = $('kobo-lyr-pin'); if (pin) pin.hidden = true;
          api.playback.seek(t);
        }
      });
    });
    syncNowLyricsHighlight(api.getState().position || 0, true);
  }

  function syncNowLyricsHighlight(position, forceScroll = false) {
    if (!state.nowOpen || !npState.lines.length) return;
    let active = -1;
    for (let i = 0; i < npState.lines.length; i++) {
      if (!npState.lines[i].tr && Number(npState.lines[i].t) <= position + 0.08) active = i;
    }
    if (active === npState.activeIdx && !forceScroll) return;
    npState.activeIdx = active;
    const box = $('kobo-np-lyrics');
    if (!box) return;
    const nodes = box.querySelectorAll('p[data-lyr-idx]');
    let curEl = null;
    nodes.forEach((p, i) => {
      const isCur = i === active || (active >= 0 && i === active + 1 && npState.lines[i]?.tr);
      const isNear = !isCur && active >= 0 && Math.abs(i - active) <= 2;
      p.classList.toggle('cur', isCur);
      p.classList.toggle('near', isNear);
      if (i === active) curEl = p;
    });
    if (curEl && (!npState.userScrolled || forceScroll)) {
      curEl.scrollIntoView({ behavior: forceScroll ? 'auto' : 'smooth', block: 'center' });
    }
  }

  async function fetchNowLyrics(trackId) {
    const token = ++npState.epoch;
    npState.trackId = trackId || '';
    npState.activeIdx = -1;
    npState.userScrolled = false;
    const pin = $('kobo-lyr-pin'); if (pin) pin.hidden = true;

    if (!api.isLive()) {
      npState.lines = [];
      npState.lyricState = 'offline';
      renderNowLyricsDom();
      return;
    }
    if (!trackId) {
      npState.lines = [];
      npState.lyricState = 'none';
      renderNowLyricsDom();
      return;
    }
    npState.lyricState = 'loading';
    renderNowLyricsDom();
    try {
      const res = await api.nowPlaying.snapshot();
      if (token !== npState.epoch) return;
      npState.lines = Array.isArray(res?.lines) ? res.lines : [];
      npState.lyricState = npState.lines.length ? 'ready' : (res?.lyricState || 'none');
      renderNowLyricsDom();
    } catch {
      if (token !== npState.epoch) return;
      npState.lines = [];
      npState.lyricState = 'none';
      renderNowLyricsDom();
    }
  }

  function renderNowSheet() {
    const np = $('kobo-np');
    if (!np) return;
    const st = api.getState();
    const curTrack = st.trackId ? getTrackMap().get(String(st.trackId)) : null;
    const curAlbum = curTrack?._koboAlbumId ? getAlbumMap().get(curTrack._koboAlbumId) : null;
    const [h1, h2] = huePair(st.album || st.title);
    const dur = Number(st.duration) || 0;
    const pos = Math.max(0, Math.min(dur || Infinity, Number(st.position) || 0));

    np.style.setProperty('--h1', h1);
    np.style.setProperty('--h2', h2);
    np.innerHTML = `<div class="tint"></div>
      <header class="np-head">
        <button type="button" class="ib" id="kobo-np-close" title="收起（Esc）">${I('down')}</button>
        <div class="actions">
          <div class="sort-wrap">
            <span class="slbl">视图</span>
            <select id="kobo-np-theme" aria-label="播放详情页主题">
              <option value="default" selected>KŌBŌ · 封面与歌词</option>
              <option value="instrument">音频仪表（140段频谱 / 峰均比）</option>
              <option value="terminal">音频终端（李萨如相位仪）</option>
            </select>
            <svg class="i schev"><use href="#ki-down"/></svg>
          </div>
          <button type="button" class="ib" id="kobo-np-full" title="全屏（F11）">${I('full')}</button>
        </div>
      </header>
      <div class="np-body">
        <div class="np-left">
          <div class="np-art">
            <svg class="halo" viewBox="0 0 200 200"><circle cx="100" cy="100" r="66"/><circle class="d" cx="100" cy="100" r="80"/><circle cx="100" cy="100" r="95"/></svg>
            ${getCoverHtml(getHdCoverUrl(st.coverUrl), st.album || st.title)}
          </div>
          <h1 id="kobo-np-title">${esc(st.title || '未在播放')}</h1>
          <p class="artist" style="cursor:pointer" id="kobo-np-artist">${esc(st.artist || '—')}</p>
          <p class="album" style="cursor:${curAlbum ? 'pointer' : 'default'}" id="kobo-np-album">${esc(st.album || '')}${curAlbum?.year ? ' · ' + curAlbum.year : ''}</p>
          <div class="tag-row">${curTrack ? getQualityChipsHtml(curTrack) : ''}<span class="pill dac" id="kobo-np-spec">${esc(formatOutputSpec(st))}</span></div>
          <div class="prog">
            <span id="kobo-np-pos">${mmss(pos)}</span>
            <div class="bar" id="kobo-np-seek"><i id="kobo-np-bar" style="--p:${dur ? ((pos / dur) * 100).toFixed(2) : 0}%"></i></div>
            <span id="kobo-np-dur">${mmss(dur)}</span>
          </div>
          <div class="np-ctrl">
            <button type="button" class="ib ${st.favorite ? 'on' : ''}" id="kobo-np-fav" title="喜欢当前歌曲">${I('heart')}</button>
            <button type="button" class="ib" id="kobo-np-prev" title="上一首">${I('prev')}</button>
            <button type="button" class="np-play" id="kobo-np-play" title="播放 / 暂停">${I(st.playing ? 'pause' : 'play')}</button>
            <button type="button" class="ib" id="kobo-np-next" title="下一首">${I('next')}</button>
          </div>
        </div>
        <div class="lyrics" id="kobo-np-lyrics" role="region" aria-label="同步歌词"></div>
      </div>
      <button type="button" class="k-lyr-pin" id="kobo-lyr-pin" hidden>回到当前句</button>
      <p class="lyr-meta">LRC SYNC · 点击歌词行跳转进度 · ESC 收起</p>`;

    $('kobo-np-close')?.addEventListener('click', () => closeNowSheet());
    $('kobo-np-full')?.addEventListener('click', () => api.window.toggleFullscreen());
    $('kobo-np-fav')?.addEventListener('click', () => api.playback.favoriteCurrent());
    $('kobo-np-prev')?.addEventListener('click', () => api.playback.previous());
    $('kobo-np-play')?.addEventListener('click', () => api.playback.togglePlay());
    $('kobo-np-next')?.addEventListener('click', () => api.playback.next());

    $('kobo-np-artist')?.addEventListener('click', () => {
      if (st.artist) { closeNowSheet(); go('artist/' + encodeURIComponent(st.artist)); }
    });
    $('kobo-np-album')?.addEventListener('click', () => {
      if (curAlbum) { closeNowSheet(); go('album/' + encodeURIComponent(curAlbum.id)); }
    });

    $('kobo-np-theme')?.addEventListener('change', e => {
      const val = e.target.value;
      if (val === 'instrument' || val === 'terminal') {
        closeNowSheet();
        api.overlays.openNowPlaying(val);
      }
    });

    bindSeekBar(
      $('kobo-np-seek'),
      ratio => {
        const d = Number(api.getState().duration) || 0;
        const pEl = $('kobo-np-pos'); if (pEl) pEl.textContent = mmss(ratio * d);
        const bEl = $('kobo-np-bar'); if (bEl) bEl.style.setProperty('--p', (ratio * 100).toFixed(2) + '%');
      },
      ratio => {
        const d = Number(api.getState().duration) || 0;
        if (d > 0) api.playback.seek(ratio * d);
      }
    );

    const lyrBox = $('kobo-np-lyrics');
    const pinBtn = $('kobo-lyr-pin');
    lyrBox?.addEventListener('wheel', () => {
      npState.userScrolled = true;
      if (pinBtn && npState.lines.length) pinBtn.hidden = false;
    }, { passive: true });
    pinBtn?.addEventListener('click', () => {
      npState.userScrolled = false;
      pinBtn.hidden = true;
      syncNowLyricsHighlight(api.getState().position || 0, true);
    });

    fetchNowLyrics(st.trackId);
  }

  core.registerNowPlaying({
    open: renderNowSheet,
    close: () => { npState.epoch++; }
  });

  core.onStateSync(st => {
    if (!state.nowOpen) return;
    if ((st.trackId || '') !== npState.trackId) {
      renderNowSheet();
      return;
    }
    const dur = Number(st.duration) || 0;
    const pos = Math.max(0, Math.min(dur || Infinity, Number(st.position) || 0));
    const pEl = $('kobo-np-pos'); if (pEl) pEl.textContent = mmss(pos);
    const dEl = $('kobo-np-dur'); if (dEl) dEl.textContent = mmss(dur);
    const bEl = $('kobo-np-bar'); if (bEl) bEl.style.setProperty('--p', dur ? ((pos / dur) * 100).toFixed(2) + '%' : '0%');
    const playEl = $('kobo-np-play'); if (playEl) playEl.innerHTML = I(st.playing ? 'pause' : 'play');
    const favEl = $('kobo-np-fav'); if (favEl) favEl.classList.toggle('on', !!st.favorite);
    const specEl = $('kobo-np-spec'); if (specEl) specEl.textContent = formatOutputSpec(st);
    syncNowLyricsHighlight(pos, false);
  });

  // =========================================================================
  // Global Delegated Handlers Inside #kobo-page-view
  // =========================================================================
  const pageView = $('kobo-page-view');
  if (pageView) {
    // Click handlers (play track, play album, favorite toggle, star rating, sort direction)
    pageView.addEventListener('click', async e => {
      const playAl = e.target.closest('[data-play-album]');
      if (playAl) {
        e.stopPropagation();
        const al = getAlbumMap().get(playAl.dataset.playAlbum);
        if (al?.trackIds?.length) api.playback.playAll(al.trackIds);
        return;
      }
      const playBtn = e.target.closest('[data-play]');
      if (playBtn) {
        e.stopPropagation();
        const tid = playBtn.dataset.play;
        const row = playBtn.closest('.trow');
        if (row?.dataset.folderTrack && api.isLive()) {
          api.trackAction.invoke('play', { queue: false, trackIds: [tid] }).catch(err => toast(err?.message || '播放失败'));
        } else {
          api.playback.playTrack(tid);
        }
        return;
      }
      const favBtn = e.target.closest('[data-fav]');
      if (favBtn) {
        e.stopPropagation();
        const tid = favBtn.dataset.fav;
        const nextVal = !favBtn.classList.contains('on');
        favBtn.classList.toggle('on', nextVal);
        if (api.isLive()) {
          try {
            const snap = await api.browse.favorite(tid, nextVal);
            if (snap) applyBrowseSnapshot(snap);
            if (state.route === 'favorites') renderCurrentRoute(false);
          } catch (err) {
            favBtn.classList.toggle('on', !nextVal);
            toast(err?.message || '更新收藏失败');
          }
        }
        return;
      }
      const starBtn = e.target.closest('[data-star]');
      if (starBtn) {
        e.stopPropagation();
        const tid = starBtn.dataset.tid;
        const clicked = Number(starBtn.dataset.star);
        const curRating = trackRating({ id: tid });
        const nextRating = clicked === curRating ? 0 : clicked;
        if (api.isLive()) {
          try {
            const snap = await api.browse.rating(tid, nextRating);
            if (snap) applyBrowseSnapshot(snap);
            renderCurrentRoute(false);
          } catch (err) { toast(err?.message || '评分失败'); }
        }
        return;
      }
      const dirBtn = e.target.closest('[data-dir]');
      if (dirBtn) {
        const k = dirBtn.dataset.dir;
        if (k === 'song') state.songAsc = !state.songAsc;
        else if (k === 'album') state.albumAsc = !state.albumAsc;
        else if (k === 'artist') state.artistAsc = !state.artistAsc;
        else if (k === 'artistDetailSong') state.artistDetailSongAsc = !state.artistDetailSongAsc;
        else if (k === 'artistDetailAlbum') state.artistDetailAlbumAsc = !state.artistDetailAlbumAsc;
        else if (k === 'browse') state.browseAsc = !state.browseAsc;
        renderCurrentRoute(false);
      }
    });

    // Double-click or Enter on track rows
    pageView.addEventListener('dblclick', e => {
      const row = e.target.closest('.trow[data-track-id]');
      if (!row || row.dataset.queueIndex !== undefined || e.target.closest('button, input, select, .link')) return;
      const tid = row.dataset.trackId;
      if (row.dataset.folderTrack && api.isLive()) {
        api.trackAction.invoke('play', { queue: false, trackIds: [tid] }).catch(err => toast(err?.message || '播放失败'));
      } else {
        api.playback.playTrack(tid);
      }
    });

    pageView.addEventListener('keydown', e => {
      if (e.key !== 'Enter') return;
      const row = e.target.closest('.trow[data-track-id]');
      if (!row || row.dataset.queueIndex !== undefined || e.target !== row) return;
      e.preventDefault();
      api.playback.playTrack(row.dataset.trackId);
    });

    // Right-click menu on artist cards & artist detail avatars (edit avatar / play / queue)
    pageView.addEventListener('contextmenu', e => {
      const target = e.target.closest('.arcard[data-artist-name], .hero.artist .av-well[data-artist-avatar]');
      if (!target) return;
      e.preventDefault();
      e.stopPropagation();
      const name = target.dataset.artistName || target.dataset.artistAvatar || '';
      if (!name) return;
      const isAA = target.dataset.artistAa === '1';
      const pool = isAA ? getAlbumArtists() : getArtists();
      const ar = pool.find(item => item.name === name);
      const trackIds = (ar?.tracks || []).map(t => t.id).filter(Boolean);
      const currentImg = target.querySelector('.av img')?.getAttribute('src') || '';
      window.CelesteTrackMenu?.artist?.(e, { name, isAlbumArtist: isAA, hasTracks: trackIds.length > 0 }, async op => {
        if (op === 'editAvatar') {
          window.CelesteArtistAvatar?.open({ name, isAlbumArtist: isAA, currentUrl: currentImg });
        } else if (op === 'pickLocalAvatar') {
          window.CelesteArtistAvatar?.openLocal({ name, isAlbumArtist: isAA, currentUrl: currentImg });
        } else if (op === 'searchOnlineAvatar') {
          window.CelesteArtistAvatar?.openSearch({ name, isAlbumArtist: isAA, currentUrl: currentImg });
        } else if (op === 'resetAvatar') {
          await window.CelesteArtistAvatar?.reset(name, isAA);
        } else if (op === 'playArtist' && trackIds.length) {
          api.playback.playAll(trackIds);
        } else if (op === 'queueArtist' && trackIds.length) {
          try {
            await api.trackAction.invoke('addQueue', { queue: false, trackIds });
            toast(`已将 ${name} 的 ${trackIds.length} 首歌曲加入播放队列`);
          } catch (err) { toast(err?.message || '添加失败'); }
        }
      });
    });

    // Sort select changes
    pageView.addEventListener('change', e => {
      const sel = e.target.closest('select[data-sort]');
      if (!sel) return;
      const k = sel.dataset.sort;
      if (k === 'song') { state.songSort = sel.value; state.songLimit = 80; }
      else if (k === 'album') { state.albumSort = sel.value; state.albumLimit = 60; }
      else if (k === 'artist') { state.artistSort = sel.value; state.artistLimit = 60; }
      else if (k === 'artistDetailSong') state.artistDetailSongSort = sel.value;
      else if (k === 'artistDetailAlbum') state.artistDetailAlbumSort = sel.value;
      else if (k === 'browse') { state.browseSort = sel.value; state.browseLimit = 80; }
      renderCurrentRoute(false);
    });
  }

  // Refresh active browse/queue/folder views whenever track-menu mutates state
  api.on('tracksChanged', () => {
    const base = state.route.split('/')[0];
    if (['favorites', 'ratings', 'recent', 'mostPlayed', 'playlists', 'playlist'].includes(base)) {
      syncBrowseCache(true).then(() => renderCurrentRoute(false)).catch(() => {});
    } else if (base === 'queue') {
      loadQueueData(false);
    } else if (base === 'folders' && folderState.current) {
      selectFolderNode(folderState.current);
    }
  });

  // ---- Register All 12+ Routes into CelesteKoboCore ----
  core.registerPages({
    home: window.CelesteKoboHome,
    overview: window.CelesteKoboHome,
    songs: renderSongs,
    albums: renderAlbums,
    album: renderAlbumDetail,
    artists: view => renderArtists(view, false),
    albumArtists: view => renderArtists(view, true),
    artist: (view, parts) => renderArtistDetail(view, parts, false),
    albumArtist: (view, parts) => renderArtistDetail(view, parts, true),
    favorites: view => renderCollection(view, 'favorites'),
    ratings: view => renderCollection(view, 'ratings'),
    recent: view => renderCollection(view, 'recent'),
    mostPlayed: view => renderCollection(view, 'mostPlayed'),
    playlists: renderPlaylists,
    playlist: renderPlaylistDetail,
    folders: renderFolders,
    queue: renderQueue
  });
})();
