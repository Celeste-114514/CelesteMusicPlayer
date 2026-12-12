/* ==========================================================================
   KŌBŌ × Celeste — Unified Primary Shell Core (Stage 2)
   Replaces the legacy overlay/polling hack with a true unified shell built
   on window.CelesteApi. Hosts DSP / Tags / Settings seamlessly inside
   #kobo-hosted-slot and reuses Signal Path, 4-Tab Audio Settings, Context
   Menu, Instrument/Terminal Now Playing, and 3D Record Room natively.
   ========================================================================== */
(() => {
  'use strict';

  const STORAGE_KEY = 'celeste.ui.mode';
  const root = document.documentElement;
  if (location.search.includes('shot')) root.classList.add('shot');

  const api = window.CelesteApi;
  const shell = () => window.CelesteShell;
  const transport = () => window.CelesteTransport;

  let uiMode = localStorage.getItem(STORAGE_KEY) || 'kobo';
  root.dataset.ui = uiMode;

  const $ = id => document.getElementById(id);
  const I = name => `<svg class="i"><use href="#ki-${name}"/></svg>`;
  const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const coll = new Intl.Collator('zh-CN', { numeric: true, sensitivity: 'base' });

  const hash = str => {
    let h = 2166136261;
    const s = String(str || 'kobo');
    for (let i = 0; i < s.length; i++) {
      h ^= s.charCodeAt(i);
      h = Math.imul(h, 16777619) >>> 0;
    }
    return () => {
      h ^= h << 13; h >>>= 0;
      h ^= h >>> 17; h >>>= 0;
      h ^= h << 5; h >>>= 0;
      return h / 4294967296;
    };
  };

  const mmss = sec => {
    const s = Math.max(0, Math.floor(Number(sec) || 0));
    return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0');
  };

  const hm = sec => {
    const s = Math.max(0, Number(sec) || 0);
    const h = Math.floor(s / 3600);
    const m = Math.round((s % 3600) / 60);
    return h ? `${h} 小时 ${m} 分` : `${m} 分钟`;
  };

  const ORDER_NAMES = {
    Sequential: '顺序播放',
    Random: '随机播放',
    ListLoop: '列表循环',
    TrackLoop: '单曲循环',
    TrackOnce: '单曲播放'
  };

  const OUTPUT_MODE_NAMES = {
    Shared: 'WASAPI 共享',
    WasapiShared: 'WASAPI 共享',
    WasapiExclusive: 'WASAPI 独占',
    Asio: 'ASIO'
  };

  const HOSTED_PAGES = {
    tags: { id: 'tags-page', title: '标签编辑器' },
    dsp: { id: 'dsp-page', title: '音效处理' },
    settings: { id: 'settings-page', title: '设置' }
  };

  // ---- Shared UI State (never fakes backend audio/library state) ----
  const state = {
    route: 'home',
    query: '',
    songSort: 'title',
    songAsc: true,
    songFmt: 'all',
    songLimit: 80,
    albumSort: 'title',
    albumAsc: true,
    albumLimit: 60,
    artistSort: 'name',
    artistAsc: true,
    artistLimit: 60,
    artistDetailSongSort: 'title',
    artistDetailSongAsc: true,
    artistDetailAlbumSort: 'year',
    artistDetailAlbumAsc: false,
    browseSort: 'default',
    browseAsc: true,
    browseLimit: 80,
    ratingFilter: -1,
    queueLimit: 120,
    queueQuery: '',
    folderLimit: 80,
    nowOpen: false,
    seeking: false,
    volDragging: false,
    hostedPage: '',
    lastNavPage: 'home'
  };

  const navHistory = [];
  const navForward = [];
  let pageRenderers = {};
  let nowPlayingModule = null;
  let stateSyncHooks = [];
  let currentTrackMap = new Map();
  let currentAlbumMap = new Map();
  let currentArtistList = null;
  let currentAlbumArtistList = null;
  let browseStatsMap = new Map(); // trackId -> { favorite, rating, playCount, lastPlayed }
  let browsePlaylists = [];
  let browseLoaded = false;
  let toastTimer = 0;

  // ---- Palette helper for cover placeholders ----
  const FALLBACK_PALETTES = [
    ['#2b4c5e', '#1a2f3b'], ['#6b3e2e', '#3e2117'], ['#3d5342', '#233126'],
    ['#54426b', '#312541'], ['#6b5835', '#3e321d'], ['#4a535e', '#2a3038'],
    ['#6e3b4b', '#41202b'], ['#2f5856', '#1b3534']
  ];
  function paletteFor(seed) {
    const r = hash(seed || 'celeste');
    return FALLBACK_PALETTES[Math.floor(r() * FALLBACK_PALETTES.length)];
  }

  // ---- Mount Unified KŌBŌ Shell DOM (#kobo-root) ----
  const koboRoot = document.createElement('div');
  koboRoot.id = 'kobo-root';
  koboRoot.innerHTML = `
<svg width="0" height="0" style="position:absolute" aria-hidden="true">
  <symbol id="ki-home" viewBox="0 0 24 24"><path d="M3.5 10.5 12 3.5l8.5 7"/><path d="M5.5 9v11.5h13V9"/></symbol>
  <symbol id="ki-music" viewBox="0 0 24 24"><path d="M9 18V5.5l11-2V16"/><circle cx="6.5" cy="18" r="2.5"/><circle cx="17.5" cy="16" r="2.5"/></symbol>
  <symbol id="ki-disc" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="2.3"/></symbol>
  <symbol id="ki-user" viewBox="0 0 24 24"><circle cx="12" cy="8" r="4"/><path d="M4.5 20.5a7.5 7.5 0 0 1 15 0"/></symbol>
  <symbol id="ki-users" viewBox="0 0 24 24"><circle cx="9" cy="8" r="3.3"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M15.8 5.2a3.2 3.2 0 0 1 0 6.4"/><path d="M18 14.5a6 6 0 0 1 3.5 5.5"/></symbol>
  <symbol id="ki-folder" viewBox="0 0 24 24"><path d="M3.5 7A1.5 1.5 0 0 1 5 5.5h4l2 2.5h8a1.5 1.5 0 0 1 1.5 1.5v8.5A1.5 1.5 0 0 1 19 19.5H5A1.5 1.5 0 0 1 3.5 18z"/></symbol>
  <symbol id="ki-heart" viewBox="0 0 24 24"><path d="M12 19.5s-7.2-4.4-8.8-9C2.1 7.3 4.2 4.5 7.3 4.5c1.9 0 3.5 1 4.7 2.7 1.2-1.7 2.8-2.7 4.7-2.7 3.1 0 5.2 2.8 4.1 6-1.6 4.6-8.8 9-8.8 9z"/></symbol>
  <symbol id="ki-star" viewBox="0 0 24 24"><path d="m12 3.5 2.6 5.3 5.8.8-4.2 4.1 1 5.8L12 16.8l-5.2 2.7 1-5.8-4.2-4.1 5.8-.8z"/></symbol>
  <symbol id="ki-clock" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></symbol>
  <symbol id="ki-chart" viewBox="0 0 24 24"><path d="M6 19.5v-7M12 19.5v-14M18 19.5v-10M3.5 19.5h17"/></symbol>
  <symbol id="ki-playlist" viewBox="0 0 24 24"><path d="M3.5 6h12M3.5 11h12M3.5 16h7"/><path d="M18 17.5V9l3-.8"/><circle cx="16" cy="17.5" r="2"/></symbol>
  <symbol id="ki-queue" viewBox="0 0 24 24"><path d="M3.5 6h17M3.5 11.5h10M3.5 17h10"/><path d="m16.5 13.5 4.5 3-4.5 3z"/></symbol>
  <symbol id="ki-list" viewBox="0 0 24 24"><path d="M8.5 6h12M8.5 12h12M8.5 18h12M4 6h.1M4 12h.1M4 18h.1"/></symbol>
  <symbol id="ki-chain" viewBox="0 0 24 24"><path d="M10.5 13.5 13.5 10.5M8 12l-1.6 1.6a2.6 2.6 0 0 0 3.7 3.7L11.7 15.7M16 12l1.6-1.6a2.6 2.6 0 0 0-3.7-3.7L12.3 8.3"/></symbol>
  <symbol id="ki-tag" viewBox="0 0 24 24"><path d="M3.5 12V5A1.5 1.5 0 0 1 5 3.5h7l8.5 8.5-8.5 8.5z"/><circle cx="8" cy="8" r="1.3"/></symbol>
  <symbol id="ki-wave" viewBox="0 0 24 24"><path d="M4 10v4M8 6.5v11M12 3.5v17M16 7.5v9M20 10v4"/></symbol>
  <symbol id="ki-settings" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.5V21M3 12h2.5M18.5 12H21M5.6 5.6l1.8 1.8M16.6 16.6l1.8 1.8M18.4 5.6l-1.8 1.8M7.4 16.6l-1.8 1.8"/></symbol>
  <symbol id="ki-search" viewBox="0 0 24 24"><circle cx="11" cy="11" r="6.5"/><path d="m20 20-4.2-4.2"/></symbol>
  <symbol id="ki-sun" viewBox="0 0 24 24"><circle cx="12" cy="12" r="4"/><path d="M12 3v2M12 19v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M3 12h2M19 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></symbol>
  <symbol id="ki-moon" viewBox="0 0 24 24"><path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5Z"/></symbol>
  <symbol id="ki-play" viewBox="0 0 24 24"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor" stroke="none"/></symbol>
  <symbol id="ki-pause" viewBox="0 0 24 24"><rect x="6.5" y="5" width="4" height="14" rx="1.2" fill="currentColor" stroke="none"/><rect x="13.5" y="5" width="4" height="14" rx="1.2" fill="currentColor" stroke="none"/></symbol>
  <symbol id="ki-prev" viewBox="0 0 24 24"><path d="M18 6v12l-9-6z" fill="currentColor"/><path d="M6.5 5.5v13"/></symbol>
  <symbol id="ki-next" viewBox="0 0 24 24"><path d="M6 6v12l9-6z" fill="currentColor"/><path d="M17.5 5.5v13"/></symbol>
  <symbol id="ki-seek-back" viewBox="0 0 24 24"><path d="m11 6-8 6 8 6V6Zm9 0-8 6 8 6V6Z"/></symbol>
  <symbol id="ki-seek-fwd" viewBox="0 0 24 24"><path d="m4 6 8 6-8 6V6Zm9 0 8 6-8 6V6Z"/></symbol>
  <symbol id="ki-order-Sequential" viewBox="0 0 24 24"><path d="M12 4.5v14m0 0-4.5-4.5M12 18.5l4.5-4.5"/></symbol>
  <symbol id="ki-order-ListLoop" viewBox="0 0 24 24"><path d="m17 3 3.5 3.5L17 10"/><path d="M3.5 11.5V10.5a4 4 0 0 1 4-4h13"/><path d="M7 21l-3.5-3.5L7 14"/><path d="M20.5 12.5v1a4 4 0 0 1-4 4h-13"/></symbol>
  <symbol id="ki-order-TrackLoop" viewBox="0 0 24 24"><path d="m17 3 3 3-3 3M20 6H7a3 3 0 0 0-3 3v2m3 10-3-3 3-3M4 18h13a3 3 0 0 0 3-3v-2"/><path d="m10.5 10 1.5-1v6m-1.5 0h3" stroke-width="1.5"/></symbol>
  <symbol id="ki-order-TrackOnce" viewBox="0 0 24 24"><path d="M12 4v10m0 0-4.5-4.5M12 14l4.5-4.5"/><path d="M7.5 19.5h9"/></symbol>
  <symbol id="ki-order-Random" viewBox="0 0 24 24"><path d="M3.5 7h3c2 0 3.2 1 4.2 2.7l2.6 4.6c1 1.7 2.2 2.7 4.2 2.7h3"/><path d="M3.5 17h3c1.3 0 2.3-.4 3.1-1.3"/><path d="M14.4 8.3c.8-.9 1.8-1.3 3.1-1.3h3"/><path d="m18 4.5 2.5 2.5L18 9.5M18 14.5l2.5 2.5-2.5 2.5"/></symbol>
  <symbol id="ki-shuffle" viewBox="0 0 24 24"><path d="M3.5 7h3c2 0 3.2 1 4.2 2.7l2.6 4.6c1 1.7 2.2 2.7 4.2 2.7h3"/><path d="M3.5 17h3c1.3 0 2.3-.4 3.1-1.3"/><path d="M14.4 8.3c.8-.9 1.8-1.3 3.1-1.3h3"/><path d="m18 4.5 2.5 2.5L18 9.5M18 14.5l2.5 2.5-2.5 2.5"/></symbol>
  <symbol id="ki-refresh" viewBox="0 0 24 24"><path d="M20 7v5h-5M4 17v-5h5M6.1 8a7 7 0 0 1 11.8-1L20 12M4 12l2.1 5a7 7 0 0 0 11.8-1"/></symbol>
  <symbol id="ki-lyrics" viewBox="0 0 24 24"><path d="M4 5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v10a1.5 1.5 0 0 1-1.5 1.5H9l-5 4z"/><path d="M8 9h8M8 12.5h5"/></symbol>
  <symbol id="ki-taskbar" viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 15.5h18"/><path d="M10 7.6l4.8 3.1-4.8 3.1Z" fill="currentColor" stroke="none"/></symbol>
  <symbol id="ki-mini" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="14" rx="2.5"/><rect x="12" y="11" width="6" height="5" rx="1" fill="currentColor" stroke="none"/></symbol>
  <symbol id="ki-vol" viewBox="0 0 24 24"><path d="M4 9.5v5h3.5L12 19V5L7.5 9.5z"/><path d="M15.5 9a4 4 0 0 1 0 6"/></symbol>
  <symbol id="ki-left" viewBox="0 0 24 24"><path d="m14.5 18-6-6 6-6"/></symbol>
  <symbol id="ki-right" viewBox="0 0 24 24"><path d="m9.5 18 6-6-6-6"/></symbol>
  <symbol id="ki-down" viewBox="0 0 24 24"><path d="m6 9.5 6 6 6-6"/></symbol>
  <symbol id="ki-up" viewBox="0 0 24 24"><path d="m6 14.5 6-6 6 6"/></symbol>
  <symbol id="ki-arrow-up" viewBox="0 0 24 24"><path d="M12 19V5M6.5 10.5 12 5l5.5 5.5"/></symbol>
  <symbol id="ki-arrow-down" viewBox="0 0 24 24"><path d="M12 5v14M6.5 13.5 12 19l5.5-5.5"/></symbol>
  <symbol id="ki-more" viewBox="0 0 24 24"><circle cx="5.5" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="18.5" cy="12" r="1.3" fill="currentColor"/></symbol>
  <symbol id="ki-plus" viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></symbol>
  <symbol id="ki-grip" viewBox="0 0 24 24"><circle cx="9" cy="6.5" r="1.15" fill="currentColor"/><circle cx="15" cy="6.5" r="1.15" fill="currentColor"/><circle cx="9" cy="12" r="1.15" fill="currentColor"/><circle cx="15" cy="12" r="1.15" fill="currentColor"/><circle cx="9" cy="17.5" r="1.15" fill="currentColor"/><circle cx="15" cy="17.5" r="1.15" fill="currentColor"/></symbol>
  <symbol id="ki-drive" viewBox="0 0 24 24"><rect x="3.5" y="13" width="17" height="7" rx="2"/><path d="M5.5 13 8 5h8l2.5 8"/><circle cx="16.5" cy="16.5" r=".9" fill="currentColor"/></symbol>
  <symbol id="ki-cal" viewBox="0 0 24 24"><rect x="4" y="5" width="16" height="15" rx="2"/><path d="M4 10h16M8.5 3v4M15.5 3v4"/></symbol>
  <symbol id="ki-hq" viewBox="0 0 24 24"><path d="M3.5 12h2l2-5 3 10 3-12 3 9 2-2h2"/></symbol>
  <symbol id="ki-locate" viewBox="0 0 24 24"><circle cx="12" cy="12" r="6.5"/><circle cx="12" cy="12" r="2"/><path d="M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3"/></symbol>
  <symbol id="ki-full" viewBox="0 0 24 24"><path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/></symbol>
  <symbol id="ki-min" viewBox="0 0 24 24"><path d="M5 12h14"/></symbol>
  <symbol id="ki-max" viewBox="0 0 24 24"><rect x="5" y="5" width="14" height="14" rx="2"/></symbol>
  <symbol id="ki-close" viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></symbol>
</svg>

<div class="app">
  <aside class="k-rail">
    <button class="logo" data-go="home" title="Celeste · 主页"><svg class="i"><use href="#ki-disc"/></svg></button>
    <nav class="rail-nav" aria-label="音乐分类导航">
      <button class="rbtn" data-knav="home" data-go="home" data-tip="主页"><svg class="i"><use href="#ki-home"/></svg></button>
      <button class="rbtn" data-knav="songs" data-go="songs" data-tip="歌曲"><svg class="i"><use href="#ki-music"/></svg></button>
      <button class="rbtn" data-knav="albums" data-go="albums" data-tip="专辑"><svg class="i"><use href="#ki-disc"/></svg></button>
      <button class="rbtn" data-knav="artists" data-go="artists" data-tip="艺术家"><svg class="i"><use href="#ki-user"/></svg></button>
      <button class="rbtn" data-knav="albumArtists" data-go="albumArtists" data-tip="专辑艺人"><svg class="i"><use href="#ki-users"/></svg></button>
      <button class="rbtn" data-knav="folders" data-go="folders" data-tip="文件夹"><svg class="i"><use href="#ki-folder"/></svg></button>
      <span class="rail-div"></span>
      <button class="rbtn" data-knav="favorites" data-go="favorites" data-tip="我喜欢的音乐"><svg class="i"><use href="#ki-heart"/></svg></button>
      <button class="rbtn" data-knav="ratings" data-go="ratings" data-tip="评分"><svg class="i"><use href="#ki-star"/></svg></button>
      <button class="rbtn" data-knav="recent" data-go="recent" data-tip="最近播放"><svg class="i"><use href="#ki-clock"/></svg></button>
      <button class="rbtn" data-knav="mostPlayed" data-go="mostPlayed" data-tip="播放最多"><svg class="i"><use href="#ki-chart"/></svg></button>
      <button class="rbtn" data-knav="playlists" data-go="playlists" data-tip="播放列表"><svg class="i"><use href="#ki-playlist"/></svg></button>
      <button class="rbtn" data-knav="queue" data-go="queue" data-tip="播放队列"><svg class="i"><use href="#ki-queue"/></svg></button>
    </nav>
    <span class="rail-spacer" style="height:2px"></span>
  </aside>

  <div class="k-workspace">
    <div id="h-ambient" aria-hidden="true"></div>
    <header class="topbar" id="kobo-topbar">
      <nav id="h-nav" aria-label="主导航">
        <button class="h-brand" data-home-action="home">
          <svg viewBox="0 0 40 40" fill="none" aria-hidden="true">
            ${Array.from({length:16}, (_, i) => `<path d="M20 2 Q15 12 20 16" transform="rotate(${i*22.5} 20 20)" stroke="currentColor" stroke-width="2.35" stroke-linecap="round"/>`).join('')}
          </svg>Celeste
        </button>
        <button data-home-action="home" aria-current="page"><span class="m-icon">${I('home')}</span>主页</button>
        <button popovertarget="h-library"><span class="m-icon">${I('music')}</span>音乐库${I('down')}</button>
        <button class="h-pl" data-go="playlists"><span class="m-icon">${I('playlist')}</span>歌单</button>
        <button class="h-favs" data-go="favorites"><span class="m-icon">${I('heart')}</span>喜欢</button>
        <button class="m-only" data-go="queue"><span class="m-icon">${I('queue')}</span>队列</button>
        <button class="h-room" data-home-action="room"><span class="m-icon">${I('disc')}</span>唱片室</button>
        <button class="m-only m-settings" data-hosted="settings"><span class="m-icon">
          <svg class="i" viewBox="0 0 24 24"><circle cx="12" cy="12" r="3.5"/><path d="M10 2h4l.6 2.5 2 .9L19 4.2l2.2 3.6L19.4 10v4l1.8 2.2-2.2 3.6-2.4-1.2-2 .9L14 22h-4l-.6-2.5-2-.9L5 19.8l-2.2-3.6L4.6 14v-4L2.8 7.8 5 4.2l2.4 1.2 2-.9Z"/></svg>
        </span>设置</button>
        <div id="h-library" popover>
          ${[['songs','music','歌曲'],['albums','disc','专辑'],['artists','user','艺术家'],['albumArtists','users','专辑艺人'],
             ['folders','folder','文件夹'],['playlists','playlist','歌单'],['favorites','heart','喜欢'],['ratings','star','评分'],
             ['recent','clock','最近播放'],['mostPlayed','chart','播放最多'],['queue','queue','播放队列']]
            .map(([route,icon,label]) => `<button data-go="${route}">${I(icon)}${label}</button>`).join('')}
          <button data-home-action="room">${I('disc')}唱片室</button>
          <button data-hosted="tags">${I('tag')}标签编辑器</button>
          <button data-home-action="add">${I('plus')}添加音乐</button>
          <button data-home-action="classic">${I('taskbar')}经典界面</button>
        </div>
      </nav>
      <strong class="m-only m-wordmark">Celeste</strong>
      <button id="m-custom" title="自定义主页" aria-label="自定义主页">
        <svg class="i" viewBox="0 0 24 24"><path d="M3 7h4m6 0h8M3 17h8m6 0h4"/><circle cx="10" cy="7" r="3"/><circle cx="14" cy="17" r="3"/></svg>
        <span>自定义主页</span>
      </button>
      <div class="top-left">
        <div class="top-tools" aria-label="应用工具">
          <button class="ib" id="kobo-chain-btn" title="音频链路 · 信号路径"><svg class="i"><use href="#ki-chain"/></svg></button>
          <button class="ib" data-hosted="tags" title="标签编辑器（Tags）"><svg class="i"><use href="#ki-tag"/></svg></button>
          <button class="ib" data-hosted="dsp" title="音效处理（12项 DSP）"><svg class="i"><use href="#ki-wave"/></svg></button>
          <button class="ib" data-hosted="settings" title="设置（Settings）"><svg class="i"><use href="#ki-settings"/></svg></button>
        </div>
        <button class="ib" id="kobo-back" title="返回上一页"><svg class="i"><use href="#ki-left"/></svg></button>
        <nav class="crumbs" id="kobo-crumbs" aria-label="页面路径"></nav>
      </div>
      <div class="top-right">
        <label class="k-search">
          <svg class="i"><use href="#ki-search"/></svg>
          <input id="kobo-search" placeholder="搜索唱片、艺术家或曲目" autocomplete="off">
          <kbd>/</kbd>
        </label>
        <button class="dac-pill" id="kobo-dac-btn" title="点击查看实时信号路径"><i></i><span id="kobo-top-spec">等待音频输出</span></button>
        <button class="ib" id="kobo-theme-toggle" title="切换深浅色主题"><svg class="i"><use href="#ki-moon"/></svg></button>
        <button class="ib" id="kobo-fullscreen-btn" title="全屏（F11）"><svg class="i"><use href="#ki-full"/></svg></button>
        <div class="source-wrap">
          <select class="source-select" id="kobo-library-source" aria-label="曲库来源" title="筛选曲库来源">
            <option value="all">全部来源</option>
            <option value="local">本地曲库</option>
            <option value="network">网络曲库</option>
          </select>
          <svg class="i"><use href="#ki-down"/></svg>
        </div>
        <button class="classic-pill" id="kobo-switch-classic" title="切回旧版经典界面（快捷键 Alt + K）">经典界面</button>
        <span class="vsep"></span>
        <button class="win" data-kwin="minimize" title="最小化"><svg class="i"><use href="#ki-min"/></svg></button>
        <button class="win" data-kwin="maximize" title="最大化"><svg class="i"><use href="#ki-max"/></svg></button>
        <button class="win close" data-kwin="close" title="关闭窗口"><svg class="i"><use href="#ki-close"/></svg></button>
      </div>
    </header>

    <main class="scroll" id="kobo-scroll">
      <div id="kobo-page-view"></div>
      <div id="kobo-hosted-slot" hidden></div>
    </main>

    <footer class="transport" id="kobo-transport">
      <div id="h-path" aria-label="音频链路"></div>
      <div class="tp-left">
        <div class="tp-art" id="kobo-tp-art" title="打开正在播放详情"><div class="cv" id="kobo-tp-cover"></div><span class="up-hint"><svg class="i"><use href="#ki-up"/></svg></span></div>
        <div class="ell">
          <div class="tp-title ell" id="kobo-tp-title">未在播放</div>
          <div class="tp-sub ell" id="kobo-tp-sub">Celeste Music Player</div>
          <div class="tp-spec ell" id="kobo-tp-spec">等待播放</div>
        </div>
      </div>

      <div class="tp-mid">
        <div class="tp-btns">
          <div class="tp-cluster">
            <button class="ib" id="kobo-btn-fav" title="喜欢当前歌曲"><svg class="i"><use href="#ki-heart"/></svg></button>
            <button class="ib" id="kobo-btn-order" title="列表循环 · 左键切换，右键选择"><svg class="i"><use href="#ki-order-ListLoop"/></svg></button>
            <button class="ib" id="kobo-btn-prev" title="上一首"><svg class="i"><use href="#ki-prev"/></svg></button>
            <button class="ib" id="kobo-btn-seek-back" title="快退 5 秒"><svg class="i"><use href="#ki-seek-back"/></svg></button>
          </div>
          <button class="tp-play" id="kobo-btn-play" title="播放 / 暂停"><svg class="i"><use href="#ki-play"/></svg></button>
          <div class="tp-cluster">
            <button class="ib" id="kobo-btn-seek-fwd" title="快进 5 秒"><svg class="i"><use href="#ki-seek-fwd"/></svg></button>
            <button class="ib" id="kobo-btn-next" title="下一首"><svg class="i"><use href="#ki-next"/></svg></button>
            <button class="ib" id="kobo-queue-pop-btn" title="播放队列 · 左键进队列页，右键快捷弹窗"><svg class="i"><use href="#ki-list"/></svg></button>
            <button class="ib" id="kobo-more-btn" title="更多功能（加入歌单 / 编辑标签 / 定位专辑 / 显示文件 / 复制）"><svg class="i"><use href="#ki-more"/></svg></button>
          </div>
        </div>
        <div class="prog">
          <span id="kobo-tp-pos">00:00</span>
          <div class="bar" id="kobo-tp-seek" title="点击或拖动调整播放进度"><i id="kobo-tp-bar" style="--p:0%"></i></div>
          <span id="kobo-tp-dur">00:00</span>
        </div>
      </div>

      <div class="tp-right">
        <button class="ib" id="kobo-btn-mini" title="迷你播放器"><svg class="i"><use href="#ki-mini"/></svg></button>
        <button class="ib" id="kobo-btn-taskbar" title="任务栏播放条"><svg class="i"><use href="#ki-taskbar"/></svg></button>
        <button class="ib" id="kobo-btn-lyrics" title="桌面歌词 · 左键开关，右键解锁"><svg class="i"><use href="#ki-lyrics"/></svg></button>
        <div class="vol-wrap" id="kobo-vol-wrap">
          <button class="ib" id="kobo-vol-icon" style="width:28px;height:28px" title="音量"><svg class="i"><use href="#ki-vol"/></svg></button>
          <div class="bar vol-bar" id="kobo-vol-seek" title="调整音量"><i id="kobo-vol-bar" style="--p:65%"></i></div>
        </div>
        <button class="ib" id="kobo-audio-btn" title="音频设置 · 输出 / AB 循环 / 播放速度 / 睡眠定时"><svg class="i"><use href="#ki-settings"/></svg></button>
      </div>
    </footer>
  </div>
</div>

<div class="pop-menu" id="kobo-order-menu" style="left:46%;transform:translateX(-50%)">
  <button data-order="Sequential">顺序播放</button>
  <button data-order="Random">随机播放</button>
  <button data-order="ListLoop">列表循环</button>
  <button data-order="TrackLoop">单曲循环</button>
  <button data-order="TrackOnce">单曲播放</button>
</div>

<section class="np" id="kobo-np" aria-label="正在播放"></section>
<div class="k-toast" id="kobo-toast"></div>
`;
  document.body.appendChild(koboRoot);
  koboRoot.querySelectorAll('[data-knav]').forEach(btn => {
    btn.setAttribute('aria-label', btn.dataset.tip);
  });

  const libraryMenu = $('h-library');
  libraryMenu.addEventListener('click', e => {
    if (e.target.closest('button')) libraryMenu.hidePopover();
    if (e.target.closest('[data-home-action=classic]')) setUiMode('classic');
  });
  libraryMenu.addEventListener('beforetoggle', e => {
    if (e.newState !== 'open') return;
    const anchor = $('h-nav').querySelector('[popovertarget]').getBoundingClientRect();
    const rail = koboRoot.classList.contains('tablet');
    libraryMenu.style.left = (rail ? anchor.right + 8 : anchor.left) + 'px';
    libraryMenu.style.top = (rail ? Math.max(8, Math.min(anchor.top, innerHeight - 360)) : anchor.bottom + 8) + 'px';
  });

  // ---- Classic Return Pill (injected into the REAL .shell .header-actions) ----
  function ensureClassicReturnButton() {
    const host = document.querySelector('.shell .header-actions');
    if (!host || $('kobo-return-btn')) return;
    const btn = document.createElement('button');
    btn.id = 'kobo-return-btn';
    btn.type = 'button';
    btn.className = 'kobo-return-pill';
    btn.title = '返回 KŌBŌ 界面（快捷键 Alt + K）';
    btn.innerHTML = '<i></i><span>返回 KŌBŌ</span>';
    btn.addEventListener('click', () => setUiMode('kobo'));
    host.prepend(btn);
  }
  ensureClassicReturnButton();

  function toast(msg) {
    const el = $('kobo-toast');
    if (!el || !msg) return;
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2400);
  }

  // ---- Hosted Specialist Page Docking (DSP / Tags / Settings inside KŌBŌ) ----
  const originalParents = new Map();

  function dockHostedPage(pageKey) {
    const spec = HOSTED_PAGES[pageKey];
    const slot = $('kobo-hosted-slot');
    const view = $('kobo-page-view');
    const scroller = $('kobo-scroll');
    if (!spec || !slot || !view || !scroller) return false;

    const el = $(spec.id);
    if (!el) return false;

    // Return any previously hosted page first
    undockHostedPages();

    if (!originalParents.has(spec.id)) {
      originalParents.set(spec.id, { parent: el.parentElement, next: el.nextSibling });
    }
    state.hostedPage = pageKey;
    view.hidden = true;
    slot.hidden = false;
    scroller.classList.add('is-hosted');
    slot.appendChild(el);
    el.hidden = false;

    // Drive the real underlying specialist controller via shell.navigate
    suppressShellSync = true;
    try {
      shell()?.navigate(pageKey, false);
    } finally {
      suppressShellSync = false;
    }
    el.hidden = false;
    slot.scrollTop = 0;
    return true;
  }

  function undockHostedPages() {
    const slot = $('kobo-hosted-slot');
    const view = $('kobo-page-view');
    const scroller = $('kobo-scroll');
    for (const [id, origin] of originalParents.entries()) {
      const el = $(id);
      if (el && el.parentElement === slot && origin.parent) {
        if (origin.next && origin.next.parentElement === origin.parent) {
          origin.parent.insertBefore(el, origin.next);
        } else {
          origin.parent.appendChild(el);
        }
        // Hide if classic shell isn't on this page
        if (uiMode === 'kobo') el.hidden = true;
      }
    }
    state.hostedPage = '';
    if (slot) slot.hidden = true;
    if (view) view.hidden = false;
    if (scroller) scroller.classList.remove('is-hosted');
  }

  function setUiMode(nextMode) {
    const target = nextMode === 'classic' ? 'classic' : 'kobo';
    if (uiMode === target && root.dataset.ui === target) return;
    uiMode = target;
    localStorage.setItem(STORAGE_KEY, target);
    if (target === 'classic') {
      closeNowSheet();
      const activeHosted = state.hostedPage;
      undockHostedPages();
      root.dataset.ui = 'classic';
      ensureClassicReturnButton();
      shell()?.render?.();
      if (activeHosted) shell()?.navigate(activeHosted, false);
    } else {
      root.dataset.ui = 'kobo';
      syncSourceSelect();
      syncThemeButton();
      syncWindowButtons();
      syncTransport();
      renderCurrentRoute(false);
    }
    document.dispatchEvent(new Event('celeste:uiMode'));
  }

  // ---- Library Indexing (Real C# Library Only in Live Mode) ----
  function rebuildLibraryIndex({ tracks = api.getLibrary(), albums: rawAlbums = api.getAlbums() } = {}) {
    currentTrackMap = new Map();
    tracks.forEach(t => {
      if (t && t.id) currentTrackMap.set(String(t.id), t);
    });

    currentAlbumMap = new Map();
    const albumFromTrack = new Map();
    rawAlbums.forEach(al => {
      const id = String(al.id);
      const trackIds = Array.isArray(al.trackIds) ? al.trackIds.map(String) : [];
      const albumTracks = trackIds.map(tid => currentTrackMap.get(tid)).filter(Boolean);
      const totalDur = albumTracks.reduce((s, t) => s + (Number(t.duration) || 0), 0);
      const year = Number(al.year) || Number(albumTracks[0]?.year) || 0;
      const entry = {
        ...al,
        id,
        title: al.title || '未知专辑',
        artist: al.artist || albumTracks[0]?.albumArtist || albumTracks[0]?.artist || '未知艺术家',
        year,
        trackIds,
        tracks: albumTracks,
        duration: totalDur,
        coverUrl: al.coverUrl || albumTracks[0]?.coverUrl || ''
      };
      currentAlbumMap.set(id, entry);
      trackIds.forEach(tid => albumFromTrack.set(tid, id));
    });

    // The track records already carry this reference for song-to-album navigation.
    currentTrackMap.forEach((track, id) => {
      track._koboAlbumId = albumFromTrack.get(id) || '';
    });

    currentArtistList = null;
    currentAlbumArtistList = null;
  }

  function buildArtistIndex(isAlbumArtist) {
    const map = new Map();
    for (const track of currentTrackMap.values()) {
      const name = isAlbumArtist ? track.albumArtist || track.artist : track.artist;
      const key = (name || '未知艺术家').trim() || '未知艺术家';
      let item = map.get(key);
      if (!item) {
        item = { name: key, tracks: [], albumIds: new Set(), duration: 0, latestYear: 0, coverUrl: '' };
        map.set(key, item);
      }
      item.tracks.push(track);
      item.duration += Number(track.duration) || 0;
      const y = Number(track.year) || 0;
      if (y > item.latestYear) item.latestYear = y;
      if (track._koboAlbumId) item.albumIds.add(track._koboAlbumId);
      if (!item.coverUrl && track.coverUrl) item.coverUrl = track.coverUrl;
    }
    return [...map.values()].map(a => ({
      ...a,
      isAlbumArtist,
      albums: [...a.albumIds].map(id => currentAlbumMap.get(id)).filter(Boolean)
    }));
  }

  function applyBrowseSnapshot(snapshot) {
    if (!snapshot) return;
    browseLoaded = true;
    browseStatsMap = new Map();
    (snapshot.tracks || []).forEach(item => {
      if (item && item.id) browseStatsMap.set(String(item.id), item);
    });
    browsePlaylists = Array.isArray(snapshot.playlists) ? snapshot.playlists : [];
  }

  async function syncBrowseCache(force = false) {
    if (!api.isLive()) return { tracks: [], playlists: [] };
    if (browseLoaded && !force) return { tracks: [...browseStatsMap.values()], playlists: browsePlaylists };
    const snap = await api.browse.get();
    applyBrowseSnapshot(snap);
    return snap;
  }

  // ---- Track Metadata Lazy Hydration (Debounced viewport batching, max 24/burst) ----
  const pendingMetaIds = new Set();
  let metaFlushTimer = 0;
  function flushPendingMeta() {
    metaFlushTimer = 0;
    if (!pendingMetaIds.size) return;
    const batch = [...pendingMetaIds].slice(0, 24);
    batch.forEach(id => pendingMetaIds.delete(id));
    api.requestTrackInfo(batch);
    if (pendingMetaIds.size) metaFlushTimer = setTimeout(flushPendingMeta, 120);
  }

  const metaObserver = new IntersectionObserver(entries => {
    let added = false;
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      const id = entry.target.dataset.trackId;
      if (id && !api.getMetadata(id)) { pendingMetaIds.add(id); added = true; }
      metaObserver.unobserve(entry.target);
    }
    if (added && !metaFlushTimer) metaFlushTimer = setTimeout(flushPendingMeta, 80);
  }, { root: $('kobo-scroll'), rootMargin: '80px' });

  function observeTrackMetadata(containerEl, fromChild = null) {
    if (fromChild == null) {
      metaObserver.disconnect();
      pendingMetaIds.clear();
      clearTimeout(metaFlushTimer);
      metaFlushTimer = 0;
    }
    if (!api.isLive() || !containerEl) return;
    const rows = fromChild == null
      ? containerEl.querySelectorAll('[data-track-id]:has(.q)')
      : Array.prototype.slice.call(containerEl.children, fromChild);
    for (const row of rows) {
      const id = row.dataset.trackId;
      if (id && !api.getMetadata(id)) metaObserver.observe(row);
    }
  }

  function getTrackChips(track) {
    if (!track) return [];
    const cached = api.getMetadata(track.id);
    if (cached && cached.length) return cached;
    if (Array.isArray(track.chips) && track.chips.length) return track.chips;
    return [];
  }

  function getQualityChipsHtml(track) {
    const chips = getTrackChips(track);
    if (!chips.length) return '<span class="k-badge-chip">—</span>';
    return chips.slice(0, 2).map(raw => {
      const text = String(raw || '').trim();
      const upper = text.toUpperCase();
      const cls = upper.includes('DSD') || upper.includes('DSF') || upper.includes('DFF')
        ? 'k-badge-chip dsd'
        : (upper.includes('24BIT') || upper.includes('32BIT') || upper.includes('96KHZ') || upper.includes('192KHZ'))
          ? 'k-badge-chip hi'
          : 'k-badge-chip';
      return `<span class="${cls}" title="${esc(chips.join(' · '))}">${esc(text)}</span>`;
    }).join('');
  }

  // ---- Cover & Avatar HTML Helpers ----
  function getCoverHtml(url, seed, cls = 'cv') {
    const [c1, c2] = paletteFor(seed);
    const img = url
      ? `<img src="${esc(url)}" loading="lazy" decoding="async" alt="">`
      : '';
    return `<div class="${cls}" style="background:linear-gradient(135deg,${c1},${c2})"><svg class="i cv-glyph" aria-hidden="true"><use href="#ki-disc"/></svg>${img}</div>`;
  }

  function getArtistAvatarHtml(artist) {
    const r = hash(artist?.name || 'artist');
    const h1 = Math.floor(r() * 360);
    const h2 = (h1 + 52) % 360;
    const initials = (artist?.name || '?').trim().slice(0, 1).toUpperCase();
    const fallback = artist?.coverUrl || artist?.albums?.[0]?.coverUrl || '';
    const liveUrl = api.isLive() && artist?.name ? api.artistAvatar.url(artist.name, !!artist.isAlbumArtist) : '';
    const primary = liveUrl || artist?.avatarUrl || fallback;
    const fbAttr = fallback && primary !== fallback ? ` data-fallback="${esc(fallback)}"` : '';
    const img = primary
      ? `<img src="${esc(primary)}"${fbAttr} loading="lazy" decoding="async" alt="">`
      : '';
    return `<div class="av-well" data-artist-avatar="${esc(artist?.name || '')}" data-artist-aa="${artist?.isAlbumArtist ? '1' : '0'}" title="右键编辑艺术家头像"><div class="av" style="--h1:${h1};--h2:${h2}"><span class="av-init">${esc(initials)}</span>${img}</div></div>`;
  }

  // ---- Waveform Helper (Real peaks from host, gentle fallback only while loading) ----
  const FALLBACK_WAVE = (() => {
    const r = hash('kobo-wave-placeholder');
    const out = [];
    for (let i = 0; i < 96; i++) {
      const env = Math.sin((i / 95) * Math.PI);
      out.push(Math.min(92, 16 + Math.round((0.3 + 0.7 * env) * (16 + r() * 56))));
    }
    return out;
  })();

  function getWaveformBars(trackId, count = 96) {
    const peaks = trackId ? api.getWaveform(trackId) : null;
    if (!peaks || !peaks.length) {
      if (trackId && api.isLive()) api.requestWaveform(trackId);
      return FALLBACK_WAVE;
    }
    const bars = [];
    for (let i = 0; i < count; i++) {
      const from = Math.floor((i * peaks.length) / count);
      const to = Math.max(from + 1, Math.floor(((i + 1) * peaks.length) / count));
      let lv = 0;
      for (let j = from; j < to; j++) lv = Math.max(lv, Number(peaks[j]) || 0);
      bars.push(Math.max(10, Math.min(96, Math.round(lv * 96))));
    }
    return bars;
  }

  // ---- Topbar Spec, Source Filter, Theme & Window Sync ----
  function formatOutputSpec(st) {
    const mode = OUTPUT_MODE_NAMES[st?.outputMode] || '';
    const quality = st?.quality || '';
    if (st?.busy) return '正在准备播放…';
    const joined = [mode, quality].filter(Boolean).join(' · ');
    return joined || '等待播放';
  }

  function syncSourceSelect() {
    const sel = $('kobo-library-source');
    if (!sel) return;
    const opts = api.sourceFilter.options();
    const cur = api.sourceFilter.get();
    const sig = opts.map(o => `${o.value}:${o.label}`).join('|');
    if (sel.dataset.sig !== sig) {
      sel.replaceChildren(...opts.map(o => new Option(o.label, o.value)));
      sel.dataset.sig = sig;
    }
    if (sel.value !== cur) sel.value = cur;
  }

  function syncThemeButton() {
    const btn = $('kobo-theme-toggle');
    if (!btn) return;
    const isDark = api.getThemeMode() === 'dark';
    btn.title = isDark ? '切换为浅色（暖纸）' : '切换为深色（暗夜）';
    btn.setAttribute('aria-pressed', String(isDark));
    btn.innerHTML = I(isDark ? 'sun' : 'moon');
  }

  function syncWindowButtons() {
    const ws = api.window.state();
    const fsBtn = $('kobo-fullscreen-btn');
    if (fsBtn) {
      fsBtn.classList.toggle('on', ws.fullscreen);
      fsBtn.title = ws.fullscreen ? '退出全屏（F11 / Esc）' : '全屏（F11）';
      fsBtn.setAttribute('aria-pressed', String(ws.fullscreen));
    }
  }

  // ---- In-Place Bottom Transport Sync (Dirty-Checked, Zero Wasted DOM Churn) ----
  let lastTpCover = '';
  let lastTpTrackId = '';
  let lastTpPlaying = null;
  let lastTpOrder = '';
  let lastTpFav = null;
  let lastTpSpec = '';
  let lastTpTitle = '';
  let lastTpSub = '';
  let lastRowSyncKey = '';

  function syncTransport(forceRows = false) {
    const st = api.getState();
    const dur = Math.max(0, Number(st.duration) || 0);
    const pos = Math.max(0, Math.min(dur || Infinity, Number(st.position) || 0));
    const ratio = dur > 0 ? Math.max(0, Math.min(1, pos / dur)) : 0;
    const playing = !!st.playing;
    const vol = Math.max(0, Math.min(100, Math.round(Number(st.volume ?? 65))));
    const order = ORDER_NAMES[st.playbackOrder] ? st.playbackOrder : 'ListLoop';
    const specText = formatOutputSpec(st);
    const titleText = st.title || '未在播放';
    const subText = [st.artist, st.album].filter(Boolean).join(' · ') || 'Celeste Music Player';

    if (specText !== lastTpSpec) {
      lastTpSpec = specText;
      const topSpec = $('kobo-top-spec'); if (topSpec) topSpec.textContent = specText;
      const specEl = $('kobo-tp-spec'); if (specEl) specEl.textContent = specText;
    }
    if (titleText !== lastTpTitle) {
      lastTpTitle = titleText;
      const titleEl = $('kobo-tp-title'); if (titleEl) titleEl.textContent = titleText;
    }
    if (subText !== lastTpSub) {
      lastTpSub = subText;
      const subEl = $('kobo-tp-sub'); if (subEl) subEl.textContent = subText;
    }

    const coverUrl = st.coverUrl || '';
    if (coverUrl !== lastTpCover || (st.trackId || '') !== lastTpTrackId) {
      lastTpCover = coverUrl;
      lastTpTrackId = st.trackId || '';
      const coverBox = $('kobo-tp-cover');
      if (coverBox) {
        const [c1, c2] = paletteFor(st.album || st.title);
        coverBox.style.background = `linear-gradient(135deg,${c1},${c2})`;
        coverBox.innerHTML = '<svg class="i cv-glyph" aria-hidden="true"><use href="#ki-disc"/></svg>';
        if (coverUrl) {
          const img = document.createElement('img');
          img.src = coverUrl;
          img.alt = '';
          img.decoding = 'async';
          img.addEventListener('error', () => img.remove(), { once: true });
          coverBox.append(img);
        }
      }
    }

    if (playing !== lastTpPlaying) {
      lastTpPlaying = playing;
      const playBtn = $('kobo-btn-play');
      if (playBtn) {
        playBtn.setAttribute('aria-pressed', String(playing));
        playBtn.innerHTML = I(playing ? 'pause' : 'play');
      }
    }

    const favNow = !!st.favorite;
    if (favNow !== lastTpFav) {
      lastTpFav = favNow;
      const favBtn = $('kobo-btn-fav');
      if (favBtn) {
        favBtn.classList.toggle('on', favNow);
        favBtn.setAttribute('aria-pressed', String(favNow));
      }
    }

    if (order !== lastTpOrder) {
      lastTpOrder = order;
      const orderBtn = $('kobo-btn-order');
      if (orderBtn) {
        orderBtn.title = `${ORDER_NAMES[order]} · 左键切换，右键选择`;
        orderBtn.innerHTML = I('order-' + order);
      }
      document.querySelectorAll('#kobo-order-menu [data-order]').forEach(btn => {
        btn.classList.toggle('on', btn.dataset.order === order);
      });
    }

    if (!state.seeking) {
      const posEl = $('kobo-tp-pos');
      const label = mmss(pos);
      if (posEl && posEl.textContent !== label) posEl.textContent = label;
      const barEl = $('kobo-tp-bar');
      const progress = (ratio * 100).toFixed(2) + '%';
      if (barEl && barEl.style.getPropertyValue('--p') !== progress) barEl.style.setProperty('--p', progress);
    }
    const durEl = $('kobo-tp-dur');
    const duration = mmss(dur);
    if (durEl && durEl.textContent !== duration) durEl.textContent = duration;

    const miniBtn = $('kobo-btn-mini');
    if (miniBtn) {
      const on = !!st.miniPlayer;
      if (miniBtn.classList.contains('on') !== on) {
        miniBtn.classList.toggle('on', on);
        miniBtn.classList.toggle('dot-on', on);
        miniBtn.title = `迷你播放器（${on ? '已开启' : '已关闭'}）`;
      }
    }
    const tbBtn = $('kobo-btn-taskbar');
    if (tbBtn) {
      const on = !!st.taskbarPlayer;
      if (tbBtn.classList.contains('on') !== on) {
        tbBtn.classList.toggle('on', on);
        tbBtn.classList.toggle('dot-on', on);
        tbBtn.title = `任务栏播放条（${on ? '已开启' : '已关闭'}）`;
      }
    }
    const lyrBtn = $('kobo-btn-lyrics');
    if (lyrBtn) {
      const on = !!st.desktopLyrics;
      if (lyrBtn.classList.contains('on') !== on) {
        lyrBtn.classList.toggle('on', on);
        lyrBtn.classList.toggle('dot-on', on);
        lyrBtn.title = `桌面歌词 · 左键开关，右键解锁（${on ? '已开启' : '已关闭'}）`;
      }
    }

    const volWrap = $('kobo-vol-wrap');
    const volDisabled = st.volumeEnabled === false;
    if (volWrap && volWrap.classList.contains('disabled') !== volDisabled) {
      volWrap.classList.toggle('disabled', volDisabled);
      volWrap.title = volDisabled ? '独占 / ASIO 当前使用硬件音量' : `音量 ${vol}%`;
    }
    if (!state.volDragging) {
      const volBar = $('kobo-vol-bar');
      const volume = vol + '%';
      if (volBar && volBar.style.getPropertyValue('--p') !== volume) volBar.style.setProperty('--p', volume);
    }

    // Only scan visible track rows when active track or playing state changed
    const rowSyncKey = `${state.route}|${st.trackId || ''}|${playing}`;
    if (forceRows || rowSyncKey !== lastRowSyncKey) {
      lastRowSyncKey = rowSyncKey;
      document.querySelectorAll('#kobo-page-view .trow[data-track-id]').forEach(row => {
        const active = !!st.trackId && row.dataset.trackId === st.trackId;
        row.classList.toggle('playing', active);
      });
    }

    stateSyncHooks.forEach(fn => {
      try { fn(st); } catch (err) { console.error('[KoboSync]', err); }
    });
  }

  // ---- Breadcrumbs & Routing ----
  function setCrumbs(items) {
    const nav = $('kobo-crumbs');
    if (!nav) return;
    nav.replaceChildren();
    items.forEach((item, idx) => {
      if (idx > 0) {
        const sl = document.createElement('span');
        sl.className = 'sl';
        sl.textContent = '/';
        nav.append(sl);
      }
      const a = document.createElement('a');
      a.textContent = item.label;
      if (idx === items.length - 1) {
        a.className = 'cur';
      } else if (item.route) {
        a.addEventListener('click', () => go(item.route));
      } else if (item.action) {
        a.addEventListener('click', item.action);
      }
      nav.append(a);
    });
    const backBtn = $('kobo-back');
    if (backBtn) backBtn.disabled = navHistory.length === 0 && items.length <= 1;
  }

  function updateNavHighlight(base) {
    document.querySelectorAll('#kobo-root .rbtn[data-knav]').forEach(b => {
      b.classList.toggle('on', b.dataset.knav === base);
    });
    document.querySelectorAll('#kobo-root .top-tools [data-hosted]').forEach(b => {
      b.classList.toggle('on', b.dataset.hosted === base);
    });
    const qBtn = $('kobo-queue-pop-btn');
    if (qBtn) qBtn.classList.toggle('on', base === 'queue');
  }

  function parseRoute(raw) {
    const clean = String(raw || 'home').replace(/^#/, '') || 'home';
    const parts = clean.split('/');
    const base = parts[0] || 'home';
    return { raw: clean, base, parts: parts.slice(1).map(p => { try { return decodeURIComponent(p); } catch { return p; } }) };
  }

  function openNowSheet() {
    state.nowOpen = true;
    const np = $('kobo-np');
    if (np) np.classList.add('show', 'open');
    nowPlayingModule?.open?.();
  }

  function closeNowSheet() {
    if (!state.nowOpen) return;
    state.nowOpen = false;
    const np = $('kobo-np');
    if (np) np.classList.remove('show', 'open');
    nowPlayingModule?.close?.();
  }

  function go(target, { remember = true } = {}) {
    const clean = String(target || 'home').replace(/^#/, '') || 'home';
    if (clean === 'now') {
      openNowSheet();
      return;
    }
    closeNowSheet();
    window.CelesteTrackMenu?.reset?.();
    if (remember && clean !== state.route) {
      navHistory.push(state.route);
      if (navHistory.length > 60) navHistory.shift();
      navForward.length = 0;
    }
    state.route = clean;
    if (location.hash.slice(1) !== clean) {
      history.replaceState(null, '', '#' + clean);
    }
    renderCurrentRoute(true);
  }

  function goBack() {
    if (window.CelesteMusicRoom?.isOpen?.()) { window.CelesteMusicRoom.back(); return true; }
    if (state.nowOpen) { closeNowSheet(); return true; }
    if (!navHistory.length) {
      const { base } = parseRoute(state.route);
      if (base !== 'home') { go('home', { remember: false }); return true; }
      return false;
    }
    const prev = navHistory.pop();
    navForward.push(state.route);
    state.route = prev;
    history.replaceState(null, '', '#' + prev);
    renderCurrentRoute(true);
    return true;
  }

  function goForward() {
    if (window.CelesteMusicRoom?.isOpen?.()) { window.CelesteMusicRoom.forward(); return true; }
    if (!navForward.length) return false;
    const next = navForward.pop();
    navHistory.push(state.route);
    state.route = next;
    history.replaceState(null, '', '#' + next);
    renderCurrentRoute(true);
    return true;
  }

  function renderCurrentRoute(scrollReset = false) {
    if (uiMode !== 'kobo') return;
    const parsed = parseRoute(state.route);
    const { base, parts } = parsed;

    const home = base === 'home' || base === 'overview';
    if (home !== koboRoot.classList.contains('is-home')) {
      clearTimeout(searchTimer);
      $('kobo-search').value = state.query = '';
      koboRoot.classList.toggle('is-home', home);
      if (!home) {
        koboRoot.classList.remove('tablet');
        $('m-editor')?.close();
        $('h-ambient').replaceChildren();
        $('kobo-scroll').onscroll = null;
        koboRoot.classList.remove('h-docked');
        libraryMenu.hidePopover();
      }
    }
    // Reset hosted page when moving to a KŌBŌ native route
    if (HOSTED_PAGES[base]) {
      updateNavHighlight(base);
      setCrumbs([{ label: '主页', route: 'home' }, { label: HOSTED_PAGES[base].title }]);
      dockHostedPage(base);
      return;
    }

    undockHostedPages();
    api.collection.cancelOverview();
    state.lastNavPage = base;
    updateNavHighlight(base);

    const view = $('kobo-page-view');
    const scroller = $('kobo-scroll');
    if (!view) return;

    const renderer = pageRenderers[base] || pageRenderers.home;
    if (renderer) {
      renderer(view, parts, parsed);
      observeTrackMetadata(view);
      syncTransport(true);
      if (scrollReset && scroller) scroller.scrollTop = 0;
    } else {
      setCrumbs([{ label: '主页' }]);
      view.innerHTML = '<section class="k-page"><div class="k-empty">正在载入 KŌBŌ 页面模块…</div></section>';
    }
  }

  // ---- Locate Album Helper (used by track-menu.js & transport-panels.js) ----
  function locateAlbumForTrack(trackId) {
    if (!trackId) return false;
    const id = String(trackId);
    for (const al of currentAlbumMap.values()) {
      if (al.trackIds.includes(id)) {
        go('album/' + encodeURIComponent(al.id));
        return true;
      }
    }
    return false;
  }

  // ---- Bind Shell Chrome Events ----
  $('kobo-back')?.addEventListener('click', () => goBack());
  $('kobo-chain-btn')?.addEventListener('click', () => api.overlays.toggleAudioChain());
  $('kobo-dac-btn')?.addEventListener('click', () => api.overlays.toggleAudioChain());
  $('kobo-fullscreen-btn')?.addEventListener('click', () => api.window.toggleFullscreen());
  $('kobo-switch-classic')?.addEventListener('click', () => setUiMode('classic'));

  $('kobo-theme-toggle')?.addEventListener('click', async () => {
    const next = api.getThemeMode() === 'dark' ? 'light' : 'dark';
    if (api.isLive()) {
      try {
        await api.rpc('theme', { operation: 'mode', mode: next });
      } catch (err) {
        toast(err?.message || '切换主题失败');
      }
    } else {
      root.dataset.theme = next;
      document.dispatchEvent(new CustomEvent('celeste:theme-applied', { detail: { mode: next } }));
      syncThemeButton();
    }
  });

  $('kobo-library-source')?.addEventListener('change', e => {
    api.sourceFilter.set(e.target.value);
  });

  // Search box
  let searchTimer = 0;
  $('kobo-search')?.addEventListener('input', e => {
    clearTimeout(searchTimer);
    if (koboRoot.classList.contains('is-home')) {
      searchTimer = setTimeout(() => window.CelesteKoboHome.search(e.target.value), 120);
      return;
    }
    state.query = e.target.value;
    searchTimer = setTimeout(() => {
      const { base } = parseRoute(state.route);
      if (!HOSTED_PAGES[base] && base !== 'home') renderCurrentRoute(false);
    }, 120);
  });
  $('kobo-search')?.addEventListener('keydown', e => {
    if (e.isComposing) return;
    if (koboRoot.classList.contains('is-home') && ['Enter', 'Escape'].includes(e.key)) {
      clearTimeout(searchTimer);
      if (e.key === 'Escape') e.target.value = '';
      window.CelesteKoboHome.search(e.target.value);
      e.target.blur();
      return;
    }
    if (e.key === 'Enter') {
      state.query = e.target.value;
      const { base } = parseRoute(state.route);
      const searchable = ['songs', 'albums', 'artists', 'albumArtists', 'folders', 'favorites', 'ratings', 'recent', 'mostPlayed', 'playlists', 'queue'];
      if (searchable.includes(base)) renderCurrentRoute(false);
      else go('songs');
    } else if (e.key === 'Escape') {
      e.target.blur();
    }
  });

  // Topbar tool buttons + Rail nav + Window buttons
  koboRoot.addEventListener('click', e => {
    const winBtn = e.target.closest('[data-kwin]');
    if (winBtn) {
      const act = winBtn.dataset.kwin;
      if (act === 'minimize') api.window.minimize();
      else if (act === 'maximize') api.window.maximize();
      else if (act === 'close') api.window.close();
      return;
    }
    const hostedBtn = e.target.closest('[data-hosted]');
    if (hostedBtn) {
      const target = hostedBtn.dataset.hosted;
      if (state.hostedPage === target) go(state.lastNavPage || 'home');
      else go(target);
      return;
    }
    const goEl = e.target.closest('[data-go]');
    if (goEl && !e.target.closest('button.fab, button.fav-btn, button[data-play], button[data-fav], button[data-star], select, input')) {
      go(goEl.dataset.go);
    }
  });

  // Bottom Transport Controls — 100% Real CelesteApi Protocol
  $('kobo-tp-art')?.addEventListener('click', () => go('now'));
  $('kobo-btn-fav')?.addEventListener('click', () => api.playback.favoriteCurrent());
  $('kobo-btn-order')?.addEventListener('click', () => api.playback.cycleOrder());
  $('kobo-btn-order')?.addEventListener('contextmenu', e => {
    e.preventDefault();
    $('kobo-order-menu')?.classList.toggle('open');
  });
  $('kobo-order-menu')?.addEventListener('click', e => {
    const btn = e.target.closest('[data-order]');
    if (!btn) return;
    api.playback.setPlaybackOrder(btn.dataset.order);
    $('kobo-order-menu')?.classList.remove('open');
  });
  $('kobo-btn-prev')?.addEventListener('click', () => api.playback.previous());
  $('kobo-btn-seek-back')?.addEventListener('click', () => api.playback.seekBack());
  $('kobo-btn-play')?.addEventListener('click', () => api.playback.togglePlay());
  $('kobo-btn-seek-fwd')?.addEventListener('click', () => api.playback.seekForward());
  $('kobo-btn-next')?.addEventListener('click', () => api.playback.next());
  $('kobo-queue-pop-btn')?.addEventListener('click', () => go('queue'));
  $('kobo-queue-pop-btn')?.addEventListener('contextmenu', e => {
    e.preventDefault();
    api.overlays.openQueueDialog($('kobo-queue-pop-btn'));
  });
  $('kobo-more-btn')?.addEventListener('click', () => transport()?.open('more', $('kobo-more-btn')));
  $('kobo-btn-mini')?.addEventListener('click', () => api.playback.openMiniPlayer());
  $('kobo-btn-taskbar')?.addEventListener('click', () => api.playback.toggleTaskbarPlayer());
  $('kobo-btn-lyrics')?.addEventListener('click', () => api.playback.toggleDesktopLyrics());
  $('kobo-btn-lyrics')?.addEventListener('contextmenu', e => {
    e.preventDefault();
    api.playback.unlockDesktopLyrics();
    toast('已发送解锁桌面歌词指令');
  });
  $('kobo-audio-btn')?.addEventListener('click', () => api.overlays.openAudioSettings($('kobo-audio-btn')));

  // Interactive Progress Seek Bar (Click + Pointer Drag)
  function bindSeekBar(el, onPreview, onCommit) {
    if (!el) return;
    const ratioFrom = ev => {
      const r = el.getBoundingClientRect();
      return r.width > 0 ? Math.max(0, Math.min(1, (ev.clientX - r.left) / r.width)) : 0;
    };
    el.addEventListener('pointerdown', ev => {
      if (ev.button !== 0) return;
      ev.preventDefault();
      el.setPointerCapture(ev.pointerId);
      const r0 = ratioFrom(ev);
      onPreview(r0);
      const onMove = mv => onPreview(ratioFrom(mv));
      const onUp = up => {
        el.removeEventListener('pointermove', onMove);
        el.removeEventListener('pointerup', onUp);
        el.removeEventListener('pointercancel', onUp);
        onCommit(ratioFrom(up));
      };
      el.addEventListener('pointermove', onMove);
      el.addEventListener('pointerup', onUp);
      el.addEventListener('pointercancel', onUp);
    });
  }

  bindSeekBar(
    $('kobo-tp-seek'),
    ratio => {
      state.seeking = true;
      const dur = Number(api.getState().duration) || 0;
      const posEl = $('kobo-tp-pos');
      if (posEl) posEl.textContent = mmss(ratio * dur);
      const bar = $('kobo-tp-bar');
      if (bar) bar.style.setProperty('--p', (ratio * 100).toFixed(2) + '%');
    },
    ratio => {
      state.seeking = false;
      const dur = Number(api.getState().duration) || 0;
      if (dur > 0) api.playback.seek(ratio * dur);
    }
  );

  // Interactive Volume Bar (0..100 scale, respects volumeEnabled)
  bindSeekBar(
    $('kobo-vol-seek'),
    ratio => {
      if (api.getState().volumeEnabled === false) return;
      state.volDragging = true;
      const pct = Math.round(ratio * 100);
      const bar = $('kobo-vol-bar');
      if (bar) bar.style.setProperty('--p', pct + '%');
      api.playback.setVolume(pct);
    },
    ratio => {
      if (api.getState().volumeEnabled === false) {
        toast('独占 / ASIO 当前请使用设备硬件音量');
        return;
      }
      state.volDragging = false;
      const pct = Math.round(ratio * 100);
      api.playback.setVolume(pct);
    }
  );

  // Close popups on outside click / Esc + Global Alt+K & `/` shortcuts
  // CSP-safe delegated image error fallback & loaded state (index.html uses script-src 'self')
  root.addEventListener('error', e => {
    const img = e.target;
    if (!(img instanceof HTMLImageElement)) return;
    const fb = img.dataset.fallback;
    if (fb && !img.dataset.fbTried) {
      img.dataset.fbTried = '1';
      img.src = fb;
    } else {
      img.remove();
    }
  }, true);

  root.addEventListener('load', e => {
    const img = e.target;
    if (!(img instanceof HTMLImageElement)) return;
    img.closest('.av, .cv')?.classList.add('has-img');
  }, true);

  document.addEventListener('pointerdown', e => {
    if (!e.target.closest('#kobo-order-menu, #kobo-btn-order')) {
      $('kobo-order-menu')?.classList.remove('open');
    }
  });

  document.addEventListener('keydown', e => {
    if (e.altKey && !e.ctrlKey && !e.metaKey && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      setUiMode(uiMode === 'kobo' ? 'classic' : 'kobo');
      return;
    }
    if (uiMode !== 'kobo') return;
    if (e.key === 'Escape') {
      $('kobo-order-menu')?.classList.remove('open');
      if (state.nowOpen) {
        e.preventDefault();
        closeNowSheet();
      }
    } else if (e.key === '/' && !['INPUT', 'TEXTAREA', 'SELECT'].includes(document.activeElement?.tagName) && !document.activeElement?.isContentEditable && !document.documentElement.classList.contains('rr-open')) {
      e.preventDefault();
      $('kobo-search')?.focus();
    }
  });

  // Intercept mouse side buttons for KŌBŌ navigation when active (yield to Record Room)
  window.addEventListener('mouseup', e => {
    if (uiMode !== 'kobo' || window.CelesteMusicRoom?.isOpen?.()) return;
    if (e.button === 3) { e.preventDefault(); e.stopImmediatePropagation(); goBack(); }
    else if (e.button === 4) { e.preventDefault(); e.stopImmediatePropagation(); goForward(); }
  }, true);

  // ---- Reactive Host Subscriptions (Zero Polling!) ----
  let suppressShellSync = false;

  api.on('state', () => {
    if (uiMode === 'kobo') syncTransport();
  });

  api.on('window', () => syncWindowButtons());
  api.on('theme', () => syncThemeButton());

  api.on('library', index => {
    rebuildLibraryIndex(index);
    syncSourceSelect();
    if (uiMode === 'kobo' && !state.hostedPage) renderCurrentRoute(false);
  });

  document.addEventListener('celeste:artistAvatarChanged', e => {
    const detail = e.detail || {};
    const targetName = String(detail.name || '').trim().toLowerCase();
    if (!targetName) return;
    const refreshList = (list, isAA) => {
      list?.forEach(ar => {
        if (String(ar.name || '').trim().toLowerCase() === targetName) {
          ar.avatarUrl = api.artistAvatar.url(ar.name, isAA);
        }
      });
    };
    refreshList(currentArtistList, false);
    refreshList(currentAlbumArtistList, true);
    if (uiMode !== 'kobo') return;
    document.querySelectorAll('#kobo-page-view .av-well[data-artist-avatar]').forEach(well => {
      if (String(well.dataset.artistAvatar || '').trim().toLowerCase() !== targetName) return;
      const isAA = well.dataset.artistAa === '1';
      const pool = isAA ? currentAlbumArtistList : currentArtistList;
      const ar = pool?.find(item => String(item.name || '').trim().toLowerCase() === targetName);
      if (!ar) return;
      const av = well.querySelector('.av');
      if (!av) return;
      av.classList.remove('has-img');
      av.querySelector('img')?.remove();
      const nextUrl = api.artistAvatar.url(ar.name, isAA);
      const fallback = ar.coverUrl || ar.albums?.[0]?.coverUrl || '';
      const img = document.createElement('img');
      img.alt = '';
      img.decoding = 'async';
      if (fallback && nextUrl !== fallback) img.dataset.fallback = fallback;
      img.src = nextUrl || fallback;
      av.append(img);
    });
  });

  api.on('metadata', ({ trackId, chips }) => {
    if (uiMode !== 'kobo') return;
    document.querySelectorAll(`#kobo-page-view [data-track-id="${CSS.escape(trackId)}"] .q`).forEach(cell => {
      cell.innerHTML = getQualityChipsHtml({ id: trackId, chips });
    });
  });

  api.on('waveform', ({ trackId }) => {
    if (uiMode === 'kobo' && parseRoute(state.route).base === 'home' && api.getState().trackId === trackId) {
      stateSyncHooks.forEach(fn => { try { fn(api.getState(), { waveformUpdated: true }); } catch {} });
    }
  });

  // Host-initiated navigation (Tray Menu, Mini Player Settings, Desktop Lyrics Settings, Taskbar)
  api.on('hostNavigate', ({ page }) => {
    if (uiMode !== 'kobo') return;
    if (page === 'desktop-lyrics-settings') {
      document.dispatchEvent(new CustomEvent('celeste:settings-group', { detail: 'desktopLyrics' }));
      go('settings');
    } else if (page === 'mini-settings') {
      document.dispatchEvent(new CustomEvent('celeste:settings-group', { detail: 'mini' }));
      go('settings');
    } else if (page === 'overview') {
      go('home');
    } else {
      go(page);
    }
  });

  // Catch specialist calls like CelesteTags.open([ids]) from right-click menu
  api.on('shellNavigate', ({ page }) => {
    if (suppressShellSync || uiMode !== 'kobo') return;
    if (HOSTED_PAGES[page] && state.hostedPage !== page) {
      go(page);
    }
  });

  // ---- Export Core Registry for Stage 3 Page Modules + Public API ----
  window.CelesteKoboCore = Object.freeze({
    $, I, esc, coll, hash, mmss, hm,
    ORDER_NAMES, OUTPUT_MODE_NAMES,
    api, state, toast, paletteFor,
    getTrackMap: () => currentTrackMap,
    getAlbumMap: () => currentAlbumMap,
    getArtists: () => currentArtistList ??= buildArtistIndex(false),
    getAlbumArtists: () => currentAlbumArtistList ??= buildArtistIndex(true),
    getBrowseStats: () => browseStatsMap,
    getBrowsePlaylists: () => browsePlaylists,
    isBrowseLoaded: () => browseLoaded,
    applyBrowseSnapshot,
    syncBrowseCache,
    getTrackChips,
    getQualityChipsHtml,
    getCoverHtml,
    getArtistAvatarHtml,
    getWaveformBars,
    formatOutputSpec,
    observeTrackMetadata,
    setCrumbs,
    go,
    goBack,
    goForward,
    closeNowSheet,
    renderCurrentRoute,
    bindSeekBar,
    registerPages(map) {
      pageRenderers = { ...pageRenderers, ...map };
      if (uiMode === 'kobo') renderCurrentRoute(false);
    },
    registerNowPlaying(mod) {
      nowPlayingModule = mod;
    },
    onStateSync(fn) {
      stateSyncHooks.push(fn);
    }
  });

  window.CelesteKobo = Object.freeze({
    isActive: () => uiMode === 'kobo',
    setMode: setUiMode,
    go,
    goBack,
    goForward,
    locateAlbumForTrack,
    openNow: openNowSheet,
    closeNow: closeNowSheet
  });

  // ---- Boot ----
  rebuildLibraryIndex();
  syncSourceSelect();
  syncThemeButton();
  syncWindowButtons();
  syncTransport();

  const initialHash = location.hash.slice(1);
  if (initialHash && initialHash !== 'now') state.route = initialHash;
  if (uiMode === 'kobo' && pageRenderers.home) {
    renderCurrentRoute(false);
  }
})();
