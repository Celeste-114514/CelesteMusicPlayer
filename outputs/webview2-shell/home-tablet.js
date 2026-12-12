// Customizable library-first home. The current playback session belongs to the host.
(() => {
  'use strict';
  const core = window.CelesteKoboCore;
  const { $, I, api, esc, mmss, getTrackMap, getAlbumMap, getArtists, getCoverHtml, getArtistAvatarHtml } = core;
  const root = $('kobo-root');
  const key = 'celeste.home.layout.v1';
  const sections = { quick:'快捷入口', albums:'最近聆听 / 探索专辑', picks:'随心选曲', artists:'艺术家', history:'听歌足迹' };
  const palettes = { iris:['鸢尾','#7056ba'], bay:['海湾','#3269aa'], jade:['松石','#167563'], rose:['玫瑰','#a14469'], ochre:['琥珀','#9e5327'] };
  const shortcuts = {
    shuffle:['随机播放','shuffle'], record:['随机专辑','disc'], favorites:['我喜欢的','heart'], recent:['播放历史','clock'],
    mostPlayed:['播放最多','chart'], folders:['文件夹','folder'], room:['唱片室','disc'], queue:['播放队列','queue'],
    playlists:['我的歌单','playlist'], add:['添加音乐','plus']
  };
  const defaults = () => ({ theme:'tablet', palette:'iris', density:'normal',
    order:Object.keys(sections), hidden:['history'], tiles:Object.keys(shortcuts).slice(0,4) });
  function read() {
    const prefs = defaults();
    try {
      const p = JSON.parse(localStorage.getItem(key));
      if (!p) return prefs;
      if (p.theme === 'stage') prefs.theme = 'stage';
      if (Object.hasOwn(palettes,p.palette)) prefs.palette = p.palette;
      if (['compact','large'].includes(p.density)) prefs.density = p.density;
      if (Array.isArray(p.order)) prefs.order = [...new Set([...p.order,...prefs.order])].filter(id => Object.hasOwn(sections,id));
      if (Array.isArray(p.hidden) && prefs.order.some(id => !p.hidden.includes(id))) prefs.hidden = prefs.order.filter(id => p.hidden.includes(id));
      if (p.tiles?.length === 4 && Array.isArray(p.tiles) && p.tiles.every(id => Object.hasOwn(shortcuts,id))) prefs.tiles = p.tiles;
    } catch { /* Use defaults when a WebView profile is unavailable. */ }
    return prefs;
  }

  let prefs = read();
  const tablet = () => prefs.theme === 'tablet';
  const visible = id => !prefs.hidden.includes(id);
  function apply() {
    root.classList.toggle('tablet', tablet());
    root.dataset.palette = prefs.palette;
    root.dataset.density = prefs.density;
    if (tablet()) $('h-ambient').replaceChildren();
    return tablet();
  }

  // Four original, two-tone illustrations. All paths inherit the shortcut's color.
  const art = {
    shuffle:`<g transform="rotate(-12 60 50)">
      <path d="M14 14H32Q49 14 56 31L69 60Q72 67 82 67H88V55L110 77 88 99V87H81Q60 87 51 69L38 40Q35 34 28 34H14Z" opacity=".42"/>
      <path d="M10 68H28Q36 68 40 59L53 30Q61 13 82 13H87V2L110 23 87 46V34H81Q75 34 71 42L58 71Q50 89 29 89H10Z"/>
    </g>`,
    record:`<g transform="rotate(12 66 52)">
      <rect x="11" y="20" width="74" height="74" rx="9" opacity=".44"/>
      <circle cx="74" cy="48" r="43"/><circle cx="74" cy="48" r="17" fill="var(--tile)"/><circle cx="74" cy="48" r="4"/>
      <path d="M41 48a33 33 0 0 1 33-33M74 81a33 33 0 0 0 33-33" stroke="var(--tile)" stroke-width="3" opacity=".56" fill="none"/>
    </g>`,
    favorites:`<path opacity=".42" d="M61 94Q-5 77 9 40Q18 20 43 31Q50 9 72 16Q105 30 61 94"/>
      <path transform="rotate(13 72 52)" d="M73 90C62 80 28 60 28 34C28 9 58 0 73 22C90 0 118 10 118 34C118 60 85 81 73 90"/>
      <path d="M39 14Q39 26 51 26Q39 26 39 39Q39 26 26 26Q39 26 39 14" fill="var(--tile)"/>`,
    recent:`<circle cx="69" cy="51" r="39" opacity=".32"/>
      <path d="M31 45a38 38 0 1 1 9 32" stroke="currentColor" stroke-width="10" stroke-linecap="round" fill="none"/>
      <path d="M10 32l37 5-21 20Z"/><path d="M69 30v22l15 10" fill="none" stroke="currentColor" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>`
  };
  function renderTiles() {
    $('m-quick').innerHTML = prefs.tiles.map(id => {
      const [title,icon] = shortcuts[id];
      const action = ['room','shuffle','add'].includes(id) ? 'data-home-action' : id === 'record' ? 'data-mix' : 'data-go';
      const pic = art[id] ? `<svg viewBox="0 0 124 104" fill="currentColor" aria-hidden="true">${art[id]}</svg>` : I(icon);
      return `<button ${action}="${id}"><span>${title}</span>${pic}</button>`;
    }).join('');
  }

  // Sample without shuffling the entire library or repeating a song.
  function sample(items, n) {
    const pool = [...items];
    for (let i = 0; i < Math.min(n,pool.length); i++) {
      const j = i + Math.floor(Math.random() * (pool.length - i));
      [pool[i],pool[j]] = [pool[j],pool[i]];
    }
    return pool.slice(0,n);
  }
  let pickIds = [], artistNames = [], playingKey = '';
  function sync(st) {
    const id = st.trackId + '|' + st.playing;
    if (id === playingKey) return false;
    playingKey = id;
    for (const row of root.querySelectorAll('#m-songs [data-track-id]')) {
      row.classList.toggle('current', row.dataset.trackId === st.trackId);
    }
    return true;
  }
  const tool = (id, icon, title, label='') => `<button class="h-action" data-mix="${id}" title="${title}" aria-label="${title}">${I(icon)}${label}</button>`;
  function renderPicks() {
    const tracks = getTrackMap();
    if (!pickIds.length || pickIds.some(id => !tracks.has(id))) pickIds = sample(tracks.keys(), 12);
    $('m-songs').innerHTML = pickIds.map(id => {
      const t = tracks.get(id);
      return `<div class="m-song" data-track-id="${esc(id)}">
        <button data-play="${esc(id)}" title="${esc(t.title)} · ${esc(t.artist)}">
          ${getCoverHtml(t.coverUrl || getAlbumMap().get(t._koboAlbumId)?.coverUrl, t.album || t.title)}
          <span class="h-info"><strong class="ell">${esc(t.title)}</strong><small class="ell">${esc(t.artist)}</small></span>
          <time>${mmss(t.duration)}</time>
        </button>
        <button data-append="${esc(id)}" title="加入队列" aria-label="加入队列 ${esc(t.title)}">${I('plus')}</button>
      </div>`;
    }).join('');
    playingKey = '';
    sync(api.getState());
  }
  function renderArtists() {
    const artists = new Map(getArtists().map(a => [a.name,a]));
    if (!artistNames.length || artistNames.some(name => !artists.has(name))) artistNames = sample(artists.keys(), 16);
    $('m-artists').innerHTML = artistNames.map(name => `<button data-go="artist/${encodeURIComponent(name)}">
      ${getArtistAvatarHtml(artists.get(name))}<strong class="ell">${esc(name)}</strong></button>`).join('');
  }

  function mount(box) {
    if (!getTrackMap().size) return;
    box.insertAdjacentHTML('beforeend', `
      <section data-section="quick" aria-label="快捷入口" id="m-quick"></section>
      <section data-section="picks">
        <header class="m-head"><h2>随心选曲</h2>${tool('play','play','播放这组歌曲')}
          ${tool('next','refresh','换一组歌曲','换一组')}</header>
        <div id="m-songs" data-scope-kind="tracks"></div>
      </section>
      <section data-section="artists">
        <header class="m-head"><h2>艺术家</h2>
          <button class="h-action" data-go="artists">全部艺术家${I('right')}</button>
          ${tool('artists','refresh','换一组艺术家')}</header>
        <div id="m-artists"></div>
      </section>`);
    for (const row of box.querySelectorAll('[data-section]')) {
      const id = row.dataset.section;
      row.style.order = prefs.order.indexOf(id);
      row.classList.toggle('m-off', !visible(id));
    }
    if (visible('quick')) renderTiles();
    if (visible('picks')) renderPicks();
    if (visible('artists')) renderArtists();
    box.addEventListener('click', e => {
      const action = e.target.closest('[data-mix]')?.dataset.mix;
      if (action === 'next') { pickIds = []; renderPicks(); }
      if (action === 'artists') { artistNames = []; renderArtists(); }
      if (action === 'record') {
        const [album] = sample(getAlbumMap().values(),1);
        if (album?.trackIds.length) api.playback.playAll(album.trackIds);
        else core.toast('当前来源没有可播放的专辑');
      }
      if (action === 'play') {
        const visibleIds = [...$('m-songs').children].filter(el => el.offsetWidth).map(el => el.dataset.trackId);
        api.playback.playAll(visibleIds);
      }
    });
  }

  const editor = document.createElement('dialog');
  editor.id = 'm-editor';
  editor.setAttribute('aria-label','自定义主页');
  root.append(editor);
  function refreshEditor() {
    const top = editor.querySelector('main')?.scrollTop || 0;
    const focus = document.activeElement?.dataset.focus;
    const choices = (field, options) => Object.entries(options).map(([id,title]) =>
      `<button data-field="${field}" data-value="${id}" data-focus="${id}" aria-pressed="${prefs[field] === id}">${title}</button>`).join('');
    editor.innerHTML = `
      <header><h2>自定义主页</h2><button data-close aria-label="关闭">${I('close')}</button></header>
      <main>
        <h3>布局主题</h3>
        <div class="m-segments">${choices('theme',{tablet:'漫游',stage:'沉浸'})}</div>
        ${tablet() ? `
          <h3>主题色</h3>
          <div class="m-swatches">${Object.entries(palettes).map(([id,[name,color]]) =>
            `<button style="background:${color}" title="${name}" aria-label="${name}" aria-pressed="${prefs.palette===id}" data-field="palette" data-value="${id}" data-focus="${id}"></button>`).join('')}</div>
          <h3>专辑封面</h3>
          <div class="m-segments">${choices('density',{compact:'紧凑',normal:'标准',large:'宽松'})}</div>
          <h3>主页内容</h3>
          ${prefs.order.map((id,i) => `<div class="m-option" data-row="${id}" draggable="true">
            <span aria-hidden="true">⠿</span>
            <label><input type="checkbox" data-toggle="${id}" data-focus="${id}" ${visible(id) ? 'checked' : ''} ${visible(id) && prefs.hidden.length === prefs.order.length - 1 ? 'disabled' : ''}>${sections[id]}</label>
            <button data-shift="-1" data-focus="${id}-up" title="上移" aria-label="上移${sections[id]}" ${i ? '' : 'disabled'}>${I('up')}</button>
            <button data-shift="1" data-focus="${id}-down" title="下移" aria-label="下移${sections[id]}" ${i === prefs.order.length - 1 ? 'disabled' : ''}>${I('down')}</button>
          </div>`).join('')}
          ${visible('quick') ? `<h3>快捷入口</h3><div class="m-selects">${prefs.tiles.map((selected,i) =>
            `<select data-tile="${i}" data-focus="tile-${i}" aria-label="快捷入口 ${i+1}">${Object.entries(shortcuts).map(([id,[label]]) =>
              `<option value="${id}" ${selected===id ? 'selected' : ''}>${label}</option>`).join('')}</select>`).join('')}</div>` : ''}
        ` : '<p>突出当前专辑、播放波形和音频链路。滚动浏览曲库时，播放控制会收到底部。</p>'}
      </main>
      <footer><button data-reset>恢复默认</button><button data-close>完成</button></footer>`;
    editor.querySelector('main').scrollTop = top;
    if (focus) editor.querySelector(`[data-focus="${focus}"]`)?.focus({preventScroll:true});
  }
  function update() {
    try { localStorage.setItem(key,JSON.stringify(prefs)); }
    catch { core.toast('当前环境无法保存主页偏好'); }
    core.renderCurrentRoute(false);
    refreshEditor();
  }
  function move(id,to) {
    const order = prefs.order;
    const from = order.indexOf(id);
    if (from < 0 || to < 0 || to >= order.length || to === from) return;
    order.splice(from,1);
    order.splice(to,0,id);
    update();
  }
  editor.addEventListener('dragstart',e => {
    const id = e.target.closest('[data-row]')?.dataset.row;
    if (id) e.dataTransfer.setData('text/plain',id);
  });
  editor.addEventListener('dragover',e => {
    if (e.target.closest('[data-row]')) e.preventDefault();
  });
  editor.addEventListener('drop',e => {
    e.preventDefault();
    move(e.dataTransfer.getData('text/plain'),prefs.order.indexOf(e.target.closest('[data-row]')?.dataset.row));
  });
  editor.addEventListener('change',e => {
    const {tile,toggle} = e.target.dataset;
    if (toggle) prefs.hidden = e.target.checked ? prefs.hidden.filter(id => id !== toggle) : [...prefs.hidden,toggle];
    else if (tile != null) {
      const prior = prefs.tiles.indexOf(e.target.value);
      if (prior >= 0) prefs.tiles[prior] = prefs.tiles[tile];
      prefs.tiles[tile] = e.target.value;
    } else return;
    update();
  });
  editor.addEventListener('click',e => {
    if (e.target === editor && e.clientX < editor.getBoundingClientRect().left) return editor.close();
    const btn = e.target.closest('button');
    if (!btn) return;
    const {field,value,shift} = btn.dataset;
    if (btn.hasAttribute('data-close')) return editor.close();
    if (shift) {
      const id = btn.closest('[data-row]').dataset.row;
      return move(id,prefs.order.indexOf(id) + Number(shift));
    }
    if (btn.hasAttribute('data-reset')) prefs = defaults();
    else if (field) prefs[field] = value;
    else return;
    update();
  });
  editor.addEventListener('keydown',e => e.stopPropagation());
  $('m-custom').onclick = () => { refreshEditor(); editor.showModal(); };
  window.CelesteHomeLayout = {tablet, visible, apply, mount, sync};
})();
