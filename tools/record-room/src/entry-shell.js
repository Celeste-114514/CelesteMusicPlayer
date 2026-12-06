// 网页壳入口：将三层唱片室挂载为标题栏下方的全客户区沉浸覆盖层，按需创建、退出彻底释放。
import { startRoom } from './rhine-room.js';
import { buildRoomData } from './shell-data.js';

let active = null;

function readHostTheme() {
  const attr = document.documentElement.dataset.theme;
  if (attr === 'dark' || attr === 'light') return attr;
  const mode = window.CelesteTheme?.state?.mode;
  if (mode === 'dark' || mode === 'light') return mode;
  return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}

function open() {
  if (active) return active;
  const shell = window.CelesteShell;
  if (!shell) {
    console.warn('[music-room] CelesteShell 还没就绪');
    return null;
  }

  let data;
  try {
    data = buildRoomData(shell);
  } catch (err) {
    console.error('[music-room] 曲库数据构造失败', err);
    shell.notify?.('读取曲库失败，请稍后重试。');
    return null;
  }

  if (!data.artists.length) {
    shell.notify?.('曲库里还没有专辑，先添加音乐再来唱片室。');
    return null;
  }

  // 进入前收起可能打开的旧菜单/浮层（不依赖具体模块）
  document.dispatchEvent(new CustomEvent('celeste:close-popups'));

  const ctrl = startRoom(data, {
    mode: 'shell',
    initialTheme: readHostTheme(),
    onPlay(album) {
      if (!album || !album.trackIds || !album.trackIds.length) return;
      shell.playTracks(album.trackIds);
    },
    onPlayTrack(trackId, album) {
      if (!trackId) return;
      if (typeof shell.playTrack === 'function') {
        shell.playTrack(trackId);
      } else if (album?.trackIds?.length) {
        const idx = album.trackIds.findIndex(id => String(id) === String(trackId));
        const ordered = idx > 0 ? album.trackIds.slice(idx) : album.trackIds;
        shell.playTracks(ordered);
      }
    },
    onControl(command, album) {
      const state = shell.getState?.() || {};
      if (command === 'togglePlay') {
        const hasLoaded = album?.trackIds?.length && album.trackIds.some(id => String(id) === String(state.trackId));
        if (!hasLoaded && album?.trackIds?.length && !state.trackId) {
          shell.playTracks(album.trackIds);
          return;
        }
        shell.send('togglePlay');
      } else if (command === 'previous' || command === 'next') {
        shell.send(command);
      }
    },
    onSeek(seconds) {
      if (!Number.isFinite(seconds)) return;
      shell.send('seek', { seconds: Math.max(0, seconds) });
    },
    onVolume(volume) {
      const st = shell.getState?.() || {};
      if (st.volumeEnabled === false) {
        shell.notify?.('独占 / ASIO 当前使用硬件音量，请在输出设备端调节');
        return;
      }
      const clamped = Math.max(0, Math.min(100, Math.round(volume)));
      shell.send('setVolume', { volume: clamped });
    },
    onClose: () => close(),
  });

  active = ctrl;
  document.documentElement.classList.add('rr-open');

  // 同步真实播放状态（曲目、进度、时长、音量、播放中）
  const onState = ev => {
    const st = ev.detail || shell.getState?.() || {};
    ctrl.setPlaybackState(st);
  };
  document.addEventListener('celeste:state', onState);
  onState({ detail: shell.getState?.() || {} });

  // 跟随主程序明暗切换
  const onTheme = ev => {
    const mode = ev.detail?.mode || readHostTheme();
    if (mode === 'dark' || mode === 'light') ctrl.setHostTheme?.(mode);
  };
  document.addEventListener('celeste:theme-applied', onTheme);

  // 曲库更新时按稳定 ID 平滑恢复，不暴力关窗
  const onLibrary = () => {
    try {
      const refreshed = buildRoomData(shell);
      if (refreshed.artists.length) ctrl.updateData?.(refreshed);
    } catch (err) {
      console.warn('[music-room] 曲库刷新失败', err);
    }
  };
  document.addEventListener('celeste:library', onLibrary);

  ctrl._cleanupHost = () => {
    document.removeEventListener('celeste:state', onState);
    document.removeEventListener('celeste:theme-applied', onTheme);
    document.removeEventListener('celeste:library', onLibrary);
  };
  return ctrl;
}

function close() {
  if (!active) return;
  active._cleanupHost?.();
  active.destroy();
  active = null;
  document.documentElement.classList.remove('rr-open');
}

function boot() {
  const btn = document.getElementById('open-music-room');
  if (btn) btn.addEventListener('click', () => open());
}

if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
else boot();

window.CelesteMusicRoom = {
  open,
  close,
  isOpen: () => !!active,
  back: () => active?.back(),
  forward: () => active?.forward(),
};
