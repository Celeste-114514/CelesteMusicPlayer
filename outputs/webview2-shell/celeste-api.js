/* ==========================================================================
   Celeste Unified Host API & Reactive Store (celeste-api.js)
   Single source of truth for the WebView2 v1 protocol (WebShellWindow.cs).
   Eliminates command/schema drift across KŌBŌ, Classic, and future UI skins.
   ========================================================================== */
(() => {
  'use strict';

  const ORDERS = new Set(['Sequential', 'Random', 'ListLoop', 'TrackLoop', 'TrackOnce']);
  const TRANSPORT_ACTIONS = new Set([
    'seekBack', 'seekForward', 'cycleOrder',
    'desktopLyrics', 'toggleTaskbarPlayer', 'unlockLyrics'
  ]);
  const WINDOW_ACTIONS = new Set([
    'minimize', 'maximize', 'close', 'fullscreen', 'top', 'resize', 'state'
  ]);

  const isLive = () => typeof window.chrome?.webview?.postMessage === 'function';
  const shell = () => window.CelesteShell;
  const transport = () => window.CelesteTransport;

  // ---- Reactive Event Bus ----
  const listeners = new Map();
  function on(event, handler) {
    if (!listeners.has(event)) listeners.set(event, new Set());
    listeners.get(event).add(handler);
    return () => listeners.get(event)?.delete(handler);
  }
  function emit(event, detail) {
    const set = listeners.get(event);
    if (!set || !set.size) return;
    set.forEach(fn => {
      try { fn(detail); }
      catch (err) { console.error('[CelesteApi]', event, err); }
    });
  }

  // ---- Shared Reactive State & Caches ----
  const windowState = { maximized: false, fullscreen: false };
  const metadataCache = new Map();
  const metadataInFlight = new Set();
  const waveformCache = new Map();
  let lastRawState = null;

  const todayIso = () => {
    const d = new Date();
    const pad = n => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  };

  function send(command, payload = {}) {
    shell()?.send(command, payload);
  }

  function rpc(command, payload = {}) {
    const t = transport();
    if (!t || typeof t.request !== 'function') {
      return Promise.reject(new Error('宿主通信通道尚未就绪。'));
    }
    return t.request(command, payload);
  }

  // ---- Subscribe once to Shell / Host Events ----
  document.addEventListener('celeste:message', event => {
    const msg = event.detail;
    if (!msg || msg.version !== 1) return;

    switch (msg.kind) {
      case 'celeste.state':
        if (msg.state && typeof msg.state === 'object') {
          lastRawState = { ...msg.state };
          emit('rawState', lastRawState);
        }
        break;
      case 'celeste.window':
        windowState.maximized = !!msg.maximized;
        windowState.fullscreen = !!msg.fullscreen;
        emit('window', { ...windowState });
        break;
      case 'celeste.metadata':
        if (typeof msg.trackId === 'string' && Array.isArray(msg.chips)) {
          const chips = msg.chips.filter(v => typeof v === 'string');
          metadataCache.set(msg.trackId, chips);
          metadataInFlight.delete(msg.trackId);
          emit('metadata', { trackId: msg.trackId, chips });
        }
        break;
      case 'celeste.waveform':
        if (typeof msg.trackId === 'string' && Array.isArray(msg.peaks)) {
          waveformCache.set(msg.trackId, msg.peaks);
          emit('waveform', { trackId: msg.trackId, peaks: msg.peaks });
        }
        break;
      case 'celeste.navigate':
        if (typeof msg.page === 'string') {
          emit('hostNavigate', { page: msg.page });
        }
        break;
      case 'celeste.homeChanged':
        emit('homeChanged', msg);
        break;
      case 'celeste.sourceStatus':
        emit('sourceStatus', msg);
        break;
      case 'celeste.visibility':
        emit('visibility', { visible: msg.visible !== false });
        break;
      case 'celeste.library':
        if (msg.phase === 'begin') {
          emit('libraryProgress', { phase: 'begin', total: msg.total || 0, loaded: 0 });
        } else if (msg.phase === 'batch') {
          emit('libraryProgress', { phase: 'batch', count: Array.isArray(msg.tracks) ? msg.tracks.length : 0 });
        }
        break;
    }
  });

  document.addEventListener('celeste:state', event => {
    emit('state', event.detail || shell()?.getState() || {});
  });
  document.addEventListener('celeste:library', () => {
    emit('library', {
      tracks: shell()?.getLibrary() || [],
      albums: shell()?.getAlbums() || []
    });
  });
  document.addEventListener('celeste:tracksChanged', event => {
    emit('tracksChanged', event.detail || {});
  });
  document.addEventListener('celeste:theme-applied', event => {
    emit('theme', {
      mode: document.documentElement.dataset.theme || 'light',
      presetId: document.documentElement.dataset.preset || '',
      preview: !!event.detail?.preview
    });
  });
  document.addEventListener('celeste:navigate', event => {
    emit('shellNavigate', { page: event.detail });
  });

  // ---- Validated Playback & Window Commands ----
  const playback = Object.freeze({
    playTrack(trackId) {
      if (!trackId) return;
      if (isLive()) send('playTrack', { trackId: String(trackId) });
      else shell()?.playTrack(trackId);
    },
    playAll(trackIds) {
      const ids = Array.isArray(trackIds) ? trackIds.filter(Boolean).map(String) : [];
      if (!ids.length) return;
      if (isLive()) send('playAll', { trackIds: ids });
      else shell()?.playTracks(ids);
    },
    togglePlay() {
      if (isLive()) send('togglePlay');
      else document.getElementById('play')?.click();
    },
    next() {
      if (isLive()) send('next');
      else document.getElementById('next')?.click();
    },
    previous() {
      if (isLive()) send('previous');
      else document.getElementById('previous')?.click();
    },
    seek(seconds) {
      const s = Math.max(0, Number(seconds) || 0);
      if (isLive()) send('seek', { seconds: s });
      else {
        const inp = document.getElementById('progress');
        if (inp) { inp.value = String(s); inp.dispatchEvent(new Event('change')); }
      }
    },
    seekBack() {
      if (isLive()) send('transport', { action: 'seekBack' });
      else document.getElementById('seek-back')?.click();
    },
    seekForward() {
      if (isLive()) send('transport', { action: 'seekForward' });
      else document.getElementById('seek-forward')?.click();
    },
    setVolume(volume0to100) {
      const v = Math.max(0, Math.min(100, Math.round(Number(volume0to100) || 0)));
      if (isLive()) send('setVolume', { volume: v });
      else {
        const inp = document.getElementById('volume');
        if (inp) { inp.value = String(v); inp.dispatchEvent(new Event('input')); }
      }
    },
    favoriteCurrent() {
      if (isLive()) send('favorite');
      else document.getElementById('favorite')?.click();
    },
    setPlaybackOrder(order) {
      if (!ORDERS.has(order)) return;
      if (isLive()) send('setPlaybackOrder', { order });
      else {
        const btn = document.querySelector(`#order-menu [data-order="${order}"]`);
        btn?.click();
      }
    },
    cycleOrder() {
      if (isLive()) send('transport', { action: 'cycleOrder' });
      else document.getElementById('playback-order')?.click();
    },
    toggleDesktopLyrics() {
      if (isLive()) send('transport', { action: 'desktopLyrics' });
      else shell()?.notify('桌面歌词需在桌面播放器中使用');
    },
    unlockDesktopLyrics() {
      if (isLive()) send('transport', { action: 'unlockLyrics' });
    },
    toggleTaskbarPlayer() {
      if (isLive()) send('transport', { action: 'toggleTaskbarPlayer' });
      else shell()?.notify('任务栏播放条需在桌面播放器中使用');
    },
    openMiniPlayer() {
      if (isLive()) send('miniPlayer');
      else shell()?.notify('迷你播放器需在桌面播放器中使用');
    },
    transportAction(action) {
      if (!TRANSPORT_ACTIONS.has(action)) return;
      if (isLive()) send('transport', { action });
    }
  });

  const win = Object.freeze({
    state: () => ({ ...windowState }),
    minimize: () => send('window', { action: 'minimize' }),
    maximize: () => send('window', { action: 'maximize' }),
    close: () => send('window', { action: 'close' }),
    setFullscreen(value) {
      if (isLive()) send('window', { action: 'fullscreen', value: !!value });
      else document.getElementById('window-fullscreen')?.click();
    },
    toggleFullscreen() {
      this.setFullscreen(!windowState.fullscreen);
    },
    action(action, extra = {}) {
      if (!WINDOW_ACTIONS.has(action)) return;
      send('window', { action, ...extra });
    }
  });

  // ---- Metadata & Waveform Helpers ----
  function requestTrackInfo(trackIds) {
    if (!isLive() || !Array.isArray(trackIds)) return;
    const ids = [];
    for (const raw of trackIds) {
      const id = String(raw || '');
      if (!id || metadataCache.has(id) || metadataInFlight.has(id)) continue;
      metadataInFlight.add(id);
      ids.push(id);
    }
    if (ids.length) send('trackInfo', { trackIds: ids });
  }

  function requestWaveform(trackId) {
    if (!isLive() || !trackId) return;
    const id = String(trackId);
    if (waveformCache.has(id)) {
      emit('waveform', { trackId: id, peaks: waveformCache.get(id) });
      return;
    }
    send('waveform', { trackId: id });
  }

  // ---- Source Filter Proxy (stays 100% synced with shell.js #library-source) ----
  const sourceFilter = Object.freeze({
    get() {
      return document.getElementById('library-source')?.value || 'all';
    },
    options() {
      const el = document.getElementById('library-source');
      if (!el) return [
        { value: 'all', label: '全部来源' },
        { value: 'local', label: '本地曲库' },
        { value: 'network', label: '网络曲库' }
      ];
      return [...el.options].map(o => ({ value: o.value, label: o.textContent || o.value }));
    },
    set(value) {
      const el = document.getElementById('library-source');
      if (!el || el.value === value) return;
      el.value = value;
      el.dispatchEvent(new Event('change', { bubbles: true }));
    }
  });

  // ---- Typed RPC Service Namespaces ----
  const home = Object.freeze({
    get: () => rpc('home', { operation: 'get', today: todayIso(), offsetMinutes: new Date().getTimezoneOffset() }),
    dayHistory: (date, cursor = 0, limit = 100) =>
      rpc('home', { operation: 'dayHistory', date, offsetMinutes: new Date().getTimezoneOffset(), cursor, limit })
  });

  const browse = Object.freeze({
    get: () => rpc('browse', { operation: 'get' }),
    favorite: (trackId, value) => rpc('browse', { operation: 'favorite', trackId, value: !!value }),
    rating: (trackId, value) => rpc('browse', { operation: 'rating', trackId, value: Number(value) || 0 }),
    createPlaylist: name => rpc('browse', { operation: 'createPlaylist', name }),
    playlistAction: (operation, name) => rpc('browse', { operation, ...(name ? { name } : {}) })
  });

  const folders = Object.freeze({
    roots: () => rpc('folders', { operation: 'roots' }),
    add: () => rpc('folders', { operation: 'add' }),
    children: nodeId => rpc('folders', { operation: 'children', nodeId }),
    songs: nodeId => rpc('folders', { operation: 'songs', nodeId }),
    play: nodeId => rpc('folders', { operation: 'play', nodeId }),
    queue: nodeId => rpc('folders', { operation: 'queue', nodeId })
  });

  const queue = Object.freeze({
    get: (offset = 0) => rpc('queue', { operation: 'get', offset }),
    play: (revision, index, trackId) => rpc('queue', { operation: 'play', revision, index, trackId }),
    move: (from, to, revision, trackId) => rpc('queue', { operation: 'move', from, to, revision, trackId })
  });

  const more = Object.freeze({
    get: () => rpc('more', { operation: 'get' }),
    copy: trackId => rpc('more', { operation: 'copy', trackId }),
    reveal: trackId => rpc('more', { operation: 'reveal', trackId }),
    addToPlaylist: (trackId, name) => rpc('more', { operation: 'addToPlaylist', trackId, name })
  });

  const trackAction = Object.freeze({
    get: target => rpc('trackAction', { operation: 'get', ...target }),
    invoke: (operation, target, extra = {}) => rpc('trackAction', { operation, ...target, ...extra })
  });

  const collection = Object.freeze({
    overview: (category, name) => rpc('collectionOverview', { category, name }),
    cancelOverview: () => send('cancelOverview')
  });

  const nowPlaying = Object.freeze({
    snapshot: () => rpc('nowPlaying', {}),
    visual: () => rpc('nowPlayingVisual', {}),
    setStereoSampling: enabled => send('stereoSampling', { enabled: !!enabled })
  });

  const audioChain = Object.freeze({
    get: () => rpc('audioChain', {}),
    readout: () => rpc('audioReadout', {})
  });

  const audioSettings = Object.freeze({
    get: () => rpc('audioSettings', { operation: 'get' }),
    refresh: () => rpc('audioSettings', { operation: 'refresh' }),
    setMode: mode => rpc('audioSettings', { operation: 'setMode', mode }),
    setDevice: (mode, deviceId) => rpc('audioSettings', { operation: 'setDevice', mode, deviceId }),
    setRate: rate => rpc('audioSettings', { operation: 'setRate', rate: Number(rate) }),
    setPitch: preservePitch => rpc('audioSettings', { operation: 'setPitch', preservePitch: !!preservePitch }),
    setSleep: (selection, tracks = 1, minutes = 45) =>
      rpc('audioSettings', { operation: 'setSleep', selection: Number(selection), tracks: Number(tracks), minutes: Number(minutes) }),
    ab: action => rpc('audioSettings', { operation: 'ab', action }),
    deviceMemory: enabled => rpc('audioSettings', { operation: 'deviceMemory', enabled: !!enabled }),
    saveDeviceProfile: () => rpc('audioSettings', { operation: 'saveDeviceProfile' })
  });

  const avatarStamps = new Map();
  const avatarStampKey = (name, isAlbumArtist) => `${isAlbumArtist ? 'aa|' : ''}${String(name || '').trim().toLowerCase()}`;
  const artistAvatar = Object.freeze({
    status: (name, isAlbumArtist = false) => rpc('artistAvatar', { operation: 'status', name, isAlbumArtist: !!isAlbumArtist }),
    pickLocal: () => rpc('artistAvatar', { operation: 'pickLocal' }),
    searchOnline: (query, source = 'All') => rpc('artistAvatar', { operation: 'searchOnline', query, source }),
    fetchOnline: url => rpc('artistAvatar', { operation: 'fetchOnline', url }),
    save: (name, dataUrl, isAlbumArtist = false) => rpc('artistAvatar', { operation: 'save', name, dataUrl, isAlbumArtist: !!isAlbumArtist }),
    reset: (name, isAlbumArtist = false) => rpc('artistAvatar', { operation: 'reset', name, isAlbumArtist: !!isAlbumArtist }),
    bumpStamp(name, isAlbumArtist = false, stamp = String(Date.now())) {
      const k = avatarStampKey(name, isAlbumArtist);
      avatarStamps.set(k, stamp);
      if (!isAlbumArtist) avatarStamps.set(avatarStampKey(name, true), stamp);
      return stamp;
    },
    url(name, isAlbumArtist = false) {
      if (!isLive() || !name) return '';
      const clean = String(name).trim();
      if (!clean) return '';
      const params = [];
      if (isAlbumArtist) params.push('kind=albumArtist');
      const stamp = avatarStamps.get(avatarStampKey(clean, isAlbumArtist)) || avatarStamps.get(avatarStampKey(clean, false));
      if (stamp) params.push('v=' + encodeURIComponent(stamp));
      return `https://celeste-cover.internal/avatar/${encodeURIComponent(clean)}${params.length ? '?' + params.join('&') : ''}`;
    }
  });

  // ---- Shared Specialist Overlays ----
  let recordRoomOpening;
  function openRecordRoom() {
    if (recordRoomOpening) return recordRoomOpening;
    if (window.CelesteMusicRoom?.open) return window.CelesteMusicRoom.open();

    const script = document.createElement('script');
    script.src = 'music-room.js';
    recordRoomOpening = new Promise((resolve, reject) => {
      script.onload = resolve;
      script.onerror = reject;
      document.head.append(script);
    }).then(() => window.CelesteMusicRoom.open()).catch(() => {
      script.remove();
      shell()?.notify('唱片室加载失败，请重试。');
    }).finally(() => { recordRoomOpening = undefined; });
    return recordRoomOpening;
  }
  document.getElementById('open-music-room')?.addEventListener('click', () => {
    // Once loaded, the room binds the classic button itself.
    if (!window.CelesteMusicRoom) openRecordRoom();
  });

  const overlays = Object.freeze({
    openAudioChain: () => window.CelesteAudioChain?.open(),
    closeAudioChain: () => window.CelesteAudioChain?.close(),
    toggleAudioChain: () => (window.CelesteAudioChain?.isOpen() ? window.CelesteAudioChain.close() : window.CelesteAudioChain?.open()),
    openAudioSettings: anchor => window.CelesteTransport?.open('audio', anchor),
    openQueueDialog: anchor => window.CelesteTransport?.open('queue', anchor),
    openPlaylistPicker: anchor => window.CelesteTransport?.open('playlists', anchor),
    openRecordRoom,
    openNowPlaying(theme) {
      if (theme) {
        const sel = document.getElementById('np-theme');
        if (sel && sel.value !== theme) {
          sel.value = theme;
          sel.dispatchEvent(new Event('change', { bubbles: true }));
        }
      }
      document.getElementById('now-playing-open')?.click();
    }
  });

  window.CelesteApi = Object.freeze({
    isLive,
    on,
    send,
    rpc,
    notify: msg => shell()?.notify(msg),
    getState: () => ({ ...(lastRawState || {}), ...(shell()?.getState() || {}) }),
    getLibrary: () => shell()?.getLibrary() || [],
    getAlbums: () => shell()?.getAlbums() || [],
    getMetadata: trackId => metadataCache.get(String(trackId || '')) || null,
    getWaveform: trackId => waveformCache.get(String(trackId || '')) || null,
    getThemeMode: () => document.documentElement.dataset.theme || 'light',
    requestTrackInfo,
    requestWaveform,
    sourceFilter,
    playback,
    window: win,
    home,
    browse,
    folders,
    queue,
    more,
    trackAction,
    collection,
    nowPlaying,
    audioChain,
    audioSettings,
    artistAvatar,
    overlays,
    openExternal: url => rpc('openExternal', { url })
  });
})();
