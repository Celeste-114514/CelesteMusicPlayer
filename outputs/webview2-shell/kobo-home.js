// KŌBŌ home. Album selection is independent of the playing session.
(() => {
  'use strict';
  const core = window.CelesteKoboCore;
  const { $, I, esc, mmss, hm, api, toast, getAlbumMap, getTrackMap, getArtists,
    getCoverHtml, getQualityChipsHtml, observeTrackMetadata, getWaveformBars, setCrumbs } = core;
  const active = () => window.CelesteKobo.isActive() && ['home', 'overview'].includes(core.state.route);
  let snapshot = null, homeSelectedDay = '';
  let libraryEpoch = 0, queueEpoch = 0, queue = null;
  let selected = '', mode = 'recent', query = '', randomIds = [];
  let selectionBeforeSearch = '';
  let userPickedAlbum = false;
  let lastTrackId, lastPlaying, lastOrder;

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
    query = $('kobo-search').value.trim().toLowerCase();
    view.innerHTML = `<div class="h-layout">
      <section class="h-browser" aria-label="浏览曲库">
        <header class="h-heading">
          <div id="h-tabs"></div>
          <div class="h-actions">
            ${action('shuffle', 'shuffle', '从曲库随机播放，最多 30 首', '随心听')}
            ${action('prev', 'left', '上一组专辑')}${action('next', 'right', '下一组专辑')}
            ${action('panel', 'queue', '展开播放队列')}
          </div>
        </header>
        <div id="h-shelf" data-scope-kind="albums"></div>
        <section id="h-album" aria-label="专辑曲目"></section>
      </section>
      <aside class="h-side">
        <header class="h-heading">
          <button data-home-action="queue" aria-pressed="true">播放队列</button>
          <button data-home-action="history" aria-pressed="false">听歌足迹</button>
          ${action('retry', 'refresh', '刷新队列')}
          ${action('panel', 'close', '收起播放队列')}
        </header>
        <section id="h-session">
          <div id="h-current"></div>
          <div id="h-queue"></div>
        </section>
        <section id="h-history" hidden></section>
      </aside>
    </div>`;
    const layout = view.firstElementChild;
    layout.onclick = onHomeClick;
    layout.onkeydown = e => {
      if (e.key === 'Escape' && layout.classList.contains('show-session')) {
        layout.classList.remove('show-session');
        layout.querySelector('.h-browser [data-home-action=panel]').focus();
      }
    };
    randomIds = randomIds.filter(id => getAlbumMap().has(id));
    renderBrowser();
    renderCurrent(api.getState());
    renderQueue();
    refreshQueue();
    refreshSnapshot();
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
    const counts = { songs: getTrackMap().size, albums: albums.size, artists: getArtists().length,
      favorites: snapshot?.favoriteCount };
    for (const [key, n] of Object.entries(counts)) {
      document.querySelector(`[data-knav="${key}"] .home-count`).textContent = n?.toLocaleString('zh-CN') ?? '';
    }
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
      const recentOn = mode === 'recent' && recent.length > 0;
      list = (recentOn ? recent : randomIds).map(id => albums.get(id));
      $('h-tabs').innerHTML = `${recent.length ? `<button data-home-action="recent" aria-pressed="${recentOn}">最近听过</button>` : ''}
        <button data-home-action="discover" aria-pressed="${!recentOn}">探索曲库</button>
        ${!recentOn && list.length ? action('discover', 'refresh', '换一批专辑') : ''}`;
    }
    document.querySelector('[data-home-action="shuffle"]').disabled = !getTrackMap().size;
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
    selectAlbum(chosen, keepTracks && chosen.id === selected && !!$('h-tracks'));
    syncPaging();
  }

  function selectAlbum(al, keepTracks = false) {
    selected = al.id;
    const shelf = $('h-shelf');
    for (const button of shelf.querySelectorAll('[data-select]')) {
      const on = button.dataset.select === selected;
      button.setAttribute('aria-pressed', on);
      if (on) button.scrollIntoView({ inline: 'nearest', block: 'nearest' });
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
    if (first >= 0) rows.children[first].scrollIntoView({block:'nearest'});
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

  function renderCurrent(st) {
    const track = st.trackId ? st : getTrackMap().get(snapshot?.lastTrackId);
    lastTrackId = st.trackId;
    lastPlaying = st.playing;
    lastOrder = st.playbackOrder;
    const current = $('h-current');
    if (!track) { current.replaceChildren(); return; }
    current.innerHTML = `<button class="h-now" ${st.trackId ? 'data-go="now"' : 'data-play="' + esc(track.id) + '"'}>
      ${getCoverHtml(track.coverUrl, track.album)}
      <span class="h-info"><small>${st.trackId ? st.playing ? '正在播放' : '已暂停' : '继续上次播放'}</small>
        <strong class="ell">${esc(track.title)}</strong><span class="ell">${esc(track.artist)}</span>
      </span>${I(st.trackId ? 'up' : 'play')}
    </button>${st.trackId ? '<div id="h-wave" role="slider" tabindex="0" title="点击波形跳转" aria-label="播放进度"></div>' : ''}`;
    const wave = $('h-wave');
    if (wave) {
      core.bindSeekBar(wave, ratio => syncWave({position:ratio,duration:1}), ratio => {
        if (api.getState().duration) api.playback.seek(ratio * api.getState().duration);
      });
      wave.onkeydown = e => {
        if (!['ArrowLeft','ArrowRight'].includes(e.key)) return;
        e.preventDefault();
        const {duration, position} = api.getState();
        api.playback.seek(Math.max(0, Math.min(duration, position + (e.key === 'ArrowLeft' ? -5 : 5))));
      };
      drawWave(st);
    }
  }

  function drawWave(st) {
    const wave = $('h-wave');
    if (!wave) return;
    const peaks = api.getWaveform(st.trackId);
    wave.hidden = !peaks?.length;
    if (!wave.hidden) {
      wave.innerHTML = getWaveformBars(st.trackId, 80).map(h => `<i style="height:${h}%"></i>`).join('');
      wave.progress = -1;
      syncWave(st);
    }
  }

  function syncWave(st) {
    const wave = $('h-wave');
    if (!wave || wave.hidden) return;
    const count = wave.childElementCount;
    const head = st.duration ? Math.round(count * st.position / st.duration) : 0;
    if (head !== wave.progress) {
      const start = Math.max(0, Math.min(head, wave.progress));
      for (let i = start; i < Math.min(count, Math.max(head, wave.progress)); i++) {
        wave.children[i].classList.toggle('elapsed', i < head);
      }
      wave.progress = head;
      wave.setAttribute('aria-valuenow', Math.round(100 * head / count));
    }
  }

  function renderQueue() {
    const box = $('h-queue');
    if (!queue) {
      box.innerHTML = '<p class="h-note">队列为空，点击曲目右侧的加号即可加入。</p>';
      return;
    }
    const {tracks, total, currentIndex, revision} = queue;
    const upcoming = tracks.filter(t => t.index > currentIndex);
    const count = Math.max(0, total - currentIndex - 1);
    const order = queue.order || api.getState().playbackOrder;
    const sequential = ['ListLoop', 'Sequential'].includes(order);
    box.innerHTML = `<div class="h-queue-head">
        <span>${sequential ? '接下来' : core.ORDER_NAMES[order] || '队列'} · ${count} 首</span>
        <button data-go="queue">完整队列 ${I('right')}</button>
      </div>
      <div class="h-list" data-scope-kind="queue">
        ${upcoming.map(t => `<div class="h-item" data-track-id="${esc(t.id)}" data-queue-index="${t.index}" data-queue-revision="${revision}">
          <button class="h-entry" data-jump title="播放 · ${esc(t.title)}">
            ${getCoverHtml(t.coverUrl || getTrackMap().get(t.id)?.coverUrl, t.album || t.title)}
            <span class="h-info"><strong class="ell">${esc(t.title)}</strong><small class="ell">${esc(t.artist)}</small></span>
            <time>${mmss(t.duration)}</time>
          </button>
          ${t.index > currentIndex + 1 ? `<button class="h-action row-tools" data-lift title="移到当前曲目之后" aria-label="移到当前曲目之后">${I('arrow-up')}</button>` : ''}
        </div>`).join('')}
        ${!count ? `<p class="h-note">${total ? '已到队列末尾' : '队列为空，点击曲目右侧的加号即可加入。'}</p>` : ''}
        ${count > upcoming.length ? '<button class="h-more" data-go="queue">查看完整队列</button>' : ''}
      </div>`;
  }

  async function refreshQueue() {
    if (!active() || !api.isLive()) return;
    const token = ++queueEpoch;
    try {
      let data = await api.queue.get(0);
      if (token !== queueEpoch || !active()) return;
      // The host serves pages of 200. Start at the actual occurrence, even for duplicate IDs.
      if (data.currentIndex >= 180 && data.total > data.tracks.length) {
        data = await api.queue.get(data.currentIndex);
      }
      if (token !== queueEpoch || !active()) return;
      if (queue?.revision === data.revision && queue.currentIndex === data.currentIndex &&
          queue.order === data.order && $('h-queue').querySelector('.h-list')) return;
      queue = data;
      renderQueue();
    } catch {
      if (active() && token === queueEpoch) $('h-queue').innerHTML = action('retry', 'refresh', '重新读取队列', '重新读取队列');
    }
  }

  function renderHistory() {
    const history = $('h-history');
    const rank = (title, entries, artist) => !entries?.length ? '' : `<h3>${title}</h3>
      ${entries.map(item => `<button class="h-entry" data-go="${artist ? 'artist/' + encodeURIComponent(item.name) : 'album/' + encodeURIComponent(item.id)}">
        ${getCoverHtml(item.coverUrl, item.name || item.title)}
        <span class="ell">${esc(item.name || item.title)}</span><small>${item.count} 次</small>
      </button>`).join('')}`;
    homeSelectedDay = '';
    history.innerHTML = `${snapshot && !snapshot.activityError ? buildHeatmapHtml(snapshot).html :
      action('retry-history', 'refresh', '重新读取足迹', '重新读取足迹')}
      ${rank('常听艺术家', snapshot?.topArtists, true)}
      ${rank('常听专辑', snapshot?.topAlbums, false)}`;
  }

  async function refreshSnapshot() {
    if (!active() || !api.isLive()) return;
    const token = ++libraryEpoch;
    try {
      const next = await api.home.get();
      if (!active() || libraryEpoch !== token) return;
      const changed = JSON.stringify(snapshot?.recentAlbumIds) !== JSON.stringify(next.recentAlbumIds);
      snapshot = next;
      if (changed && !query && mode === 'recent') renderBrowser(true);
      if (!api.getState().trackId) renderCurrent(api.getState());
      if (!$('h-history').hidden && !homeSelectedDay) renderHistory();
      document.querySelector('[data-knav="favorites"] .home-count').textContent = next.favoriteCount?.toLocaleString('zh-CN') ?? '';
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
      return;
    }
    if (homeAction === 'panel') {
      const layout = btn.closest('.h-layout');
      const open = layout.classList.toggle('show-session');
      layout.querySelector((open ? '.h-side' : '.h-browser') + ' [data-home-action=panel]').focus();
      return;
    }
    if (heatDay) { loadHomeDayHistory(heatDay, btn); return; }
    if (homeAction === 'queue' || homeAction === 'history') {
      const history = homeAction === 'history';
      $('h-history').hidden = !history;
      $('h-session').hidden = history;
      for (const tab of document.querySelectorAll('.h-side [data-home-action="queue"],.h-side [data-home-action="history"]')) {
        tab.setAttribute('aria-pressed', tab === btn);
      }
      document.querySelector('.h-side .h-heading [data-home-action=retry]').hidden = history;
      if (history) renderHistory();
      else refreshQueue();
      return;
    }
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
  document.querySelector('#kobo-root .home-tools').onclick = onHomeClick;
  core.onStateSync((st, meta) => {
    if (!active() || !$('h-session')) return;
    if (lastTrackId !== st.trackId || lastPlaying !== st.playing || lastOrder !== st.playbackOrder) {
      // The shell first sends an optimistic state, then posts the play command.
      // Read the queue after that command has reached the host.
      queueMicrotask(refreshQueue);
      syncRows(st);
      renderCurrent(st);
    } else if (meta?.waveformUpdated) drawWave(st);
    else syncWave(st);
  });
  api.on('tracksChanged', refreshQueue);
  api.on('homeChanged', () => { refreshSnapshot(); refreshQueue(); });
  window.CelesteKoboHome = renderHome;
})();
