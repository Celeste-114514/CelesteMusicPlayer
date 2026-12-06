// 三层唱片室统一 3D 场景与相机/动效协调器（旗舰精修版）
// 升级要点：
// 1. 工作室软箱环境贴图（暗夜/日间独立 PMREM），让拉丝铝、倒角金属、透明玻璃都有真实棚拍高光。
// 2. 更稳健的跨源封面与艺术家头像加载器（完整 anisotropy + 错误回退 + 零泄漏）。
// 3. 实体 CD 侧脊（Group）支持完整压暗与主题重绘；实体播放键雕刻图标实时同步播放/暂停。

import * as T from 'three';
import {
  VISIBLE_DRAWERS,
  ALBUM_POOL_SIZE,
  MAX_SPINES,
  THEME_PALETTES,
  createStudioEnvironment,
  createMaterials,
  buildArtistCabinet,
  buildAlbumShelf,
  buildVerticalDeck,
  drawDrawerPlate,
  drawFallbackCover,
} from './rhine-models.js';

const reducedMotionQuery = typeof window !== 'undefined' && window.matchMedia
  ? window.matchMedia('(prefers-reduced-motion: reduce)')
  : null;

function prefersReducedMotion() {
  if (reducedMotionQuery?.matches) return true;
  if (window.CelesteMotion?.state?.effective === 'off') return true;
  return false;
}

export function createScene(stage, initialArtists, options = {}) {
  let theme = options.initialTheme === 'light' ? 'light' : 'dark';
  let artists = initialArtists || [];
  const onFrameOverlay = options.onFrameOverlay || null;

  // ---- Renderer ----
  const renderer = new T.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.toneMapping = T.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.08;
  renderer.outputColorSpace = T.SRGBColorSpace;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = T.PCFShadowMap;
  stage.prepend(renderer.domElement);

  const maxAniso = Math.min(16, renderer.capabilities.getMaxAnisotropy?.() || 8);

  const scene = new T.Scene();
  const pal0 = THEME_PALETTES[theme];
  scene.background = new T.Color(pal0.bg);
  scene.fog = new T.Fog(pal0.fog, 12, 32);

  // 工作室棚拍软箱环境反射（仅懒生成当前主题 1 套，另一套等切换时按需生成，冷启动快 1 倍）
  const envTargets = { dark: null, light: null };
  function getEnvTexture(mode) {
    if (!envTargets[mode]) envTargets[mode] = createStudioEnvironment(renderer, mode);
    return envTargets[mode].texture;
  }
  scene.environment = getEnvTexture(theme);
  scene.environmentIntensity = pal0.envInt;

  const camera = new T.PerspectiveCamera(26, 1, 0.2, 80);

  // ---- 三点棚拍光 + 暖琥珀氛围轮廓光 ----
  const ambient = new T.HemisphereLight(pal0.ambientSky, pal0.ambientGround, pal0.ambientInt);
  scene.add(ambient);

  const keyLight = new T.DirectionalLight(pal0.keyColor, pal0.keyInt);
  keyLight.position.set(-4.6, 8.6, 8.2);
  keyLight.castShadow = true;
  keyLight.shadow.mapSize.set(1024, 1024);
  keyLight.shadow.bias = -0.00035;
  keyLight.shadow.normalBias = 0.018;
  keyLight.shadow.radius = 3.2;
  Object.assign(keyLight.shadow.camera, { left: -8, right: 8, top: 7, bottom: -2.5, near: 2, far: 28 });
  scene.add(keyLight);

  const fillLight = new T.DirectionalLight(pal0.fillColor, pal0.fillInt);
  fillLight.position.set(5.8, 4.4, 5.2);
  scene.add(fillLight);

  const rimLight = new T.DirectionalLight(pal0.rimColor, pal0.rimInt);
  rimLight.position.set(2.8, 5.6, -6.5);
  scene.add(rimLight);

  // ---- 统一三维世界 ----
  const world = new T.Group();
  scene.add(world);

  const mats = createMaterials(theme);

  // 地面与精工桌面
  const floorMat = new T.MeshStandardMaterial({ color: pal0.floor, roughness: 0.88, metalness: 0.05 });
  const floor = new T.Mesh(new T.PlaneGeometry(76, 76), floorMat);
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = -0.01;
  floor.receiveShadow = true;
  world.add(floor);

  const deskMesh = new T.Mesh(new T.BoxGeometry(17, 0.08, 3.5), mats.desk);
  deskMesh.position.set(1.1, -0.04, 1.92);
  deskMesh.receiveShadow = true;
  world.add(deskMesh);

  // 1. 后方直立艺术家档案抽屉柜
  const cab = buildArtistCabinet(world, mats);
  cab.cabinet.position.set(0.85, 0, -2.25);
  cab.cabinet.rotation.y = -0.14;

  // 2. 前景左侧第二层展阅架
  const shelfObj = buildAlbumShelf(world, mats);
  shelfObj.shelf.position.set(-0.55, 0.28, 1.85);
  shelfObj.shelf.rotation.y = 0.04;

  // 3. 右侧旗舰立式透明橱窗 CD 机
  const deck = buildVerticalDeck(world, mats);
  deck.deckRoot.position.set(4.05, 0.24, 1.75);
  deck.deckRoot.rotation.y = -0.18;

  // 开启真实投影
  world.traverse(obj => {
    if (!obj.isMesh) return;
    const isTrans = obj.material?.transparent || obj.material?.visible === false;
    obj.castShadow = !isTrans;
    obj.receiveShadow = true;
  });

  // ---- 纹理缓存（封面 + 艺术家头像，强制跨域并带高清各向异性过滤） ----
  const coverCache = new Map();
  const portraitCache = new Map();

  function loadImageCrossOrigin(url) {
    return new Promise(resolve => {
      if (!url) { resolve(null); return; }
      const img = new Image();
      img.crossOrigin = 'anonymous';
      img.decoding = 'async';
      img.onload = () => resolve(img.naturalWidth > 0 ? img : null);
      img.onerror = () => resolve(null);
      img.src = url;
    });
  }

  function getPortrait(artist) {
    if (!artist) return Promise.resolve(null);
    if (portraitCache.has(artist.artistId)) return portraitCache.get(artist.artistId);

    const firstCover = artist.albums.find(a => a.cover)?.cover || null;
    const pending = loadImageCrossOrigin(artist.avatar).then(img => {
      if (img) return img;
      if (disposed || !firstCover) return null;
      return loadImageCrossOrigin(firstCover);
    });
    if (portraitCache.size >= 100) {
      portraitCache.delete(portraitCache.keys().next().value);
    }
    portraitCache.set(artist.artistId, pending);
    return pending;
  }

  function applyTextureToBoundSurfaces(albumId, tex) {
    for (const c of shelfObj.cases) {
      if (c.userData.cover.userData.boundAlbumId === albumId) {
        c.userData.cover.material.map = tex;
        c.userData.cover.material.needsUpdate = true;
      }
    }
    if (deck.dockedCase.userData.cover.userData.boundAlbumId === albumId) {
      deck.dockedCase.userData.cover.material.map = tex;
      deck.dockedCase.userData.cover.material.needsUpdate = true;
    }
    if (deck.discFace.userData.boundAlbumId === albumId) {
      deck.discFace.material.map = tex;
      deck.discFace.material.needsUpdate = true;
    }
  }

  function bindCoverTexture(surfaceMesh, album, artistName) {
    if (!album) return;
    if (surfaceMesh.userData.boundAlbumId === album.albumId && surfaceMesh.userData.boundTheme === theme) {
      const cached = coverCache.get(album.albumId);
      if (cached) {
        const targetMap = cached.loaded && cached.cover ? cached.cover : cached.fallback;
        if (surfaceMesh.material.map !== targetMap) {
          surfaceMesh.material.map = targetMap;
          surfaceMesh.material.needsUpdate = true;
        }
        return;
      }
    }
    surfaceMesh.userData.boundAlbumId = album.albumId;
    surfaceMesh.userData.boundTheme = theme;

    let entry = coverCache.get(album.albumId);
    if (!entry) {
      const cv = document.createElement('canvas');
      cv.width = cv.height = 512;
      drawFallbackCover(cv.getContext('2d'), album, artistName, 512, 512, theme);
      const fallback = new T.CanvasTexture(cv);
      fallback.colorSpace = T.SRGBColorSpace;
      fallback.anisotropy = Math.min(8, maxAniso);
      entry = { fallback, cover: null, loaded: false, fallbackTheme: theme };
      coverCache.set(album.albumId, entry);

      if (album.cover) {
        loadImageCrossOrigin(album.cover).then(img => {
          if (!img || disposed || coverCache.get(album.albumId) !== entry) return;
          const tex = new T.Texture(img);
          tex.colorSpace = T.SRGBColorSpace;
          tex.anisotropy = maxAniso;
          tex.generateMipmaps = true;
          tex.minFilter = T.LinearMipmapLinearFilter;
          tex.magFilter = T.LinearFilter;
          tex.needsUpdate = true;
          entry.cover = tex;
          entry.loaded = true;
          applyTextureToBoundSurfaces(album.albumId, tex);
          requestFrame();
        });
      }
    } else if (!entry.loaded && entry.fallback && entry.fallbackTheme !== theme) {
      drawFallbackCover(entry.fallback.image.getContext('2d'), album, artistName, 512, 512, theme);
      entry.fallback.needsUpdate = true;
      entry.fallbackTheme = theme;
    }

    surfaceMesh.material.map = entry.loaded && entry.cover ? entry.cover : entry.fallback;
    surfaceMesh.material.needsUpdate = true;
  }

  function trimCoverCache() {
    if (coverCache.size <= 56) return;
    const activeIds = new Set();
    for (const c of shelfObj.cases) {
      if (c.visible && c.userData.albumId) activeIds.add(c.userData.albumId);
    }
    if (loadedAlbum?.albumId) activeIds.add(loadedAlbum.albumId);
    for (const [id, entry] of coverCache) {
      if (coverCache.size <= 40) break;
      if (activeIds.has(id)) continue;
      entry.fallback?.dispose();
      entry.cover?.dispose();
      coverCache.delete(id);
    }
  }

  // ---- 运行态 ----
  let disposed = false;
  let frameId = 0;
  let lastNow = performance.now();

  let layer = 1;
  let artistIndex = 0;
  let hoveredArtistIndex = -1;
  let drawerWindowStart = 0;

  let currentAlbums = [];
  let selectedAlbumId = null;
  let loadedAlbum = null;
  let loadedArtistName = '';

  let playing = false;
  let discSpinSpeed = 0;
  let keyPressAt = 0;
  let loadAnim = null;

  let dimLevel = 0;
  let shelfPresence = 0;
  let dockPresence = 0;

  const camPos = new T.Vector3(-0.25, 2.38, 10.15);
  const camLook = new T.Vector3(0.32, 2.08, -2.0);
  const camTargetPos = new T.Vector3(-0.25, 2.38, 10.15);
  const camTargetLook = new T.Vector3(0.32, 2.08, -2.0);
  let camInitialized = false;

  const slotRenderedKey = Array(VISIBLE_DRAWERS).fill('');

  function computeDrawerWindow(targetIdx) {
    const total = artists.length;
    if (total <= VISIBLE_DRAWERS) return 0;
    const half = Math.floor(VISIBLE_DRAWERS / 2);
    return T.MathUtils.clamp(targetIdx - half, 0, total - VISIBLE_DRAWERS);
  }

  function refreshDrawers(forceRedraw = false) {
    drawerWindowStart = computeDrawerWindow(artistIndex);
    const total = artists.length;

    cab.drawers.forEach((d, slot) => {
      const idx = drawerWindowStart + slot;
      const entry = idx < total ? artists[idx] : null;
      d.artistIndex = entry ? idx : -1;
      d.hitPanel.userData.artistIndex = d.artistIndex;
      d.group.visible = !!entry;
      if (!entry) return;

      const isFocused = idx === artistIndex;
      const renderKey = `${entry.artistId}|${idx}|${theme}|${isFocused ? 1 : 0}`;
      if (forceRedraw || slotRenderedKey[slot] !== renderKey) {
        slotRenderedKey[slot] = renderKey;
        drawDrawerPlate(d.plate, entry, idx, null, theme, isFocused);
        getPortrait(entry).then(img => {
          if (disposed || d.artistIndex !== idx) return;
          if (img) {
            drawDrawerPlate(d.plate, entry, idx, img, theme, idx === artistIndex);
            requestFrame();
          }
        });
      }

      // 实体 CD 侧脊阵列（莫兰迪建筑色系，高矮错落有致）
      const spineCount = Math.max(2, Math.min(MAX_SPINES, entry.albums.length));
      const baseColor = new T.Color(entry.tint || '#767a74');
      const hsl = { h: 0, s: 0, l: 0 };
      baseColor.getHSL(hsl);
      const step = (d.spineBayW - 0.14) / Math.max(11, spineCount);
      const startX = d.spineOriginX - (spineCount - 1) * step * 0.5;

      d.spines.forEach((spGroup, k) => {
        spGroup.visible = k < spineCount;
        if (!spGroup.visible) return;
        const c = new T.Color().setHSL(
          (hsl.h + ((k % 3) - 1) * 0.015 + 1) % 1,
          T.MathUtils.clamp(hsl.s * (theme === 'dark' ? 0.92 : 0.72), 0.08, 0.34),
          T.MathUtils.clamp(hsl.l + (k % 4) * 0.028 + (theme === 'light' ? 0.14 : -0.05), 0.24, 0.72)
        );
        spGroup.userData.mat.color.copy(c);
        spGroup.userData.baseColor = c.clone();
        const hScale = 0.94 + ((k * 37) % 6) * 0.014;
        const wScale = Math.min(1.08, (step * 0.80) / 0.078);
        spGroup.scale.set(wScale, hScale, 0.96 + ((k * 19) % 4) * 0.014);
        spGroup.position.set(startX + k * step, -0.01 - (1 - hScale) * 0.16, -0.22 + ((k % 3) - 1) * 0.008);
      });
    });
  }

  function syncAlbumPool(spawnFromDrawer = false) {
    const artist = artists[artistIndex];
    if (!artist || !currentAlbums.length) {
      shelfObj.cases.forEach(c => { c.visible = false; c.userData.albumId = null; });
      return;
    }

    const selIdx = Math.max(0, currentAlbums.findIndex(a => a.albumId === selectedAlbumId));
    selectedAlbumId = currentAlbums[selIdx].albumId;

    const desired = [];
    for (let d = -2; d <= 2; d++) {
      const idx = selIdx + d;
      if (idx >= 0 && idx < currentAlbums.length) {
        desired.push({ album: currentAlbums[idx], offset: d });
      }
    }

    const desiredIds = new Set(desired.map(x => x.album.albumId));
    const byAlbumId = new Map();
    const freeCases = [];

    for (const c of shelfObj.cases) {
      if (c.visible && c.userData.albumId && desiredIds.has(c.userData.albumId)) {
        byAlbumId.set(c.userData.albumId, c);
      } else {
        freeCases.push(c);
      }
    }

    for (const { album, offset } of desired) {
      let c = byAlbumId.get(album.albumId);
      const isNew = !c;
      if (!c) {
        c = freeCases.pop();
        if (!c) continue;
        c.visible = true;
        c.userData.albumId = album.albumId;
        c.userData.clarity = offset === 0 ? 0.35 : 0;
        if (spawnFromDrawer) {
          c.position.set(offset * 0.12, 0.72, -1.65);
          c.rotation.set(0, 1.32, 0);
          c.scale.setScalar(0.76);
        } else {
          const edgeSign = offset === 0 ? 1 : Math.sign(offset);
          c.position.set(edgeSign * 3.65, 0.72, -0.35);
          c.rotation.set(0, edgeSign * -0.92, 0);
          c.scale.setScalar(0.86);
        }
      }

      c.userData.targetOffset = offset;
      c.userData.spine.material.color.set(album.tint || '#767a74');
      bindCoverTexture(c.userData.cover, album, artist.name);

      if (isNew) byAlbumId.set(album.albumId, c);
    }

    for (const c of freeCases) {
      c.visible = false;
      c.userData.albumId = null;
    }

    trimCoverCache();
  }

  function updateCameraTargets() {
    const aspect = camera.aspect || 1.6;
    const narrow = aspect < 1.45 ? (1.45 - aspect) * 2.8 : 0;

    if (layer === 1) {
      camTargetPos.set(-0.25, 2.38, 10.35 + narrow * 2.4);
      camTargetLook.set(0.35, 2.10, -2.0);
    } else if (layer === 2) {
      camTargetPos.set(1.62, 2.15, 12.25 + narrow * 2.8);
      camTargetLook.set(1.74, 1.15, 1.75);
    } else {
      camTargetPos.set(3.95, 1.88, 9.15 + narrow * 2.2);
      camTargetLook.set(4.38, 1.32, 1.72);
    }

    if (!camInitialized || prefersReducedMotion()) {
      camPos.copy(camTargetPos);
      camLook.copy(camTargetLook);
      camInitialized = true;
    }
  }

  // ---- 静默预加载当前聚焦艺术家的前 3 张专辑封面（进入第二层瞬间秒开！） ----
  let prefetchTimer = 0;
  function scheduleAlbumPrefetch(artist) {
    clearTimeout(prefetchTimer);
    if (!artist || disposed) return;
    prefetchTimer = setTimeout(() => {
      if (disposed) return;
      for (const al of artist.albums.slice(0, 3)) {
        if (!al.cover || coverCache.has(al.albumId)) continue;
        // 触发预热但不强制建占位画布，直接预取图片进 coverCache
        loadImageCrossOrigin(al.cover).then(img => {
          if (!img || disposed || coverCache.has(al.albumId)) return;
          const tex = new T.Texture(img);
          tex.colorSpace = T.SRGBColorSpace;
          tex.anisotropy = maxAniso;
          tex.generateMipmaps = true;
          tex.minFilter = T.LinearMipmapLinearFilter;
          tex.magFilter = T.LinearFilter;
          tex.needsUpdate = true;
          coverCache.set(al.albumId, { fallback: null, cover: tex, loaded: true, fallbackTheme: theme });
          applyTextureToBoundSurfaces(al.albumId, tex);
          requestFrame();
        });
      }
    }, 220);
  }

  function setTheme(nextMode) {
    const m = nextMode === 'light' ? 'light' : 'dark';
    if (m === theme) return;
    theme = m;
    const p = THEME_PALETTES[theme];

    scene.background.setHex(p.bg);
    scene.fog.color.setHex(p.fog);
    scene.environment = getEnvTexture(theme);
    scene.environmentIntensity = p.envInt;
    floorMat.color.setHex(p.floor);

    ambient.color.setHex(p.ambientSky);
    ambient.groundColor.setHex(p.ambientGround);
    ambient.intensity = p.ambientInt;

    keyLight.color.setHex(p.keyColor);
    keyLight.intensity = p.keyInt;
    fillLight.color.setHex(p.fillColor);
    fillLight.intensity = p.fillInt;
    rimLight.color.setHex(p.rimColor);
    rimLight.intensity = p.rimInt;

    mats.applyTheme(theme);

    refreshDrawers(true);
    if (layer >= 2) syncAlbumPool(false);
    if (loadedAlbum) {
      bindCoverTexture(deck.dockedCase.userData.cover, loadedAlbum, loadedArtistName);
      bindCoverTexture(deck.discFace, loadedAlbum, loadedArtistName);
    }
    requestFrame();
  }

  function setState(next) {
    const prevLayer = layer;
    const prevArtist = artistIndex;

    if (next.artists) artists = next.artists;
    layer = next.layer ?? layer;
    artistIndex = T.MathUtils.clamp(next.artistIndex ?? artistIndex, 0, Math.max(0, artists.length - 1));
    if (Array.isArray(next.sortedAlbums)) currentAlbums = next.sortedAlbums;
    else if (artists[artistIndex]) currentAlbums = artists[artistIndex].albums;

    if (next.selectedAlbumId !== undefined) selectedAlbumId = next.selectedAlbumId;

    if (layer < 3 && loadAnim && !loadAnim.committed) {
      loadAnim = null;
      if (!loadedAlbum) deck.setLoadProgress(0);
      else deck.setLoadProgress(1);
    }

    refreshDrawers(false);

    if (layer === 1 && artists[artistIndex]) {
      scheduleAlbumPrefetch(artists[artistIndex]);
    } else if (layer === 2) {
      const spawn = prevLayer === 1 || prevArtist !== artistIndex;
      syncAlbumPool(spawn);
    } else if (layer === 3) {
      syncAlbumPool(false);
    }

    updateCameraTargets();
    requestFrame();
  }

  function startLoadDisc(album, artistName, token, onCommit) {
    if (!album) return;
    const sameAlreadyLoaded = loadedAlbum && loadedAlbum.albumId === album.albumId && !loadAnim;
    loadedAlbum = album;
    loadedArtistName = artistName || '';

    deck.dockedCase.userData.spine.material.color.set(album.tint || '#767a74');
    bindCoverTexture(deck.dockedCase.userData.cover, album, loadedArtistName);
    bindCoverTexture(deck.discFace, album, loadedArtistName);

    if (sameAlreadyLoaded || prefersReducedMotion()) {
      loadAnim = null;
      deck.setLoadProgress(1);
      onCommit?.(token);
      requestFrame();
      return;
    }

    loadAnim = {
      token,
      started: performance.now(),
      duration: 1350,
      onCommit,
      committed: false,
    };
    deck.setLoadProgress(0.01);
    requestFrame();
  }

  function syncLoadedAlbum(album, artistName) {
    if (!album) return;
    if (loadAnim && !loadAnim.committed) return;
    loadedAlbum = album;
    loadedArtistName = artistName || '';
    deck.dockedCase.userData.spine.material.color.set(album.tint || '#767a74');
    bindCoverTexture(deck.dockedCase.userData.cover, album, loadedArtistName);
    bindCoverTexture(deck.discFace, album, loadedArtistName);
    deck.setLoadProgress(1);
    requestFrame();
  }

  function setPlaying(isPlaying) {
    playing = !!isPlaying;
    deck.keyIconMat.map = playing ? deck.pauseTex : deck.playTex;
    deck.keyIconMat.needsUpdate = true;
    requestFrame();
  }

  function pressDeckKey() {
    keyPressAt = performance.now();
    requestFrame();
  }

  function setHoverArtist(idx) {
    if (hoveredArtistIndex === idx) return;
    hoveredArtistIndex = idx;
    requestFrame();
  }

  // ---- 渲染循环 ----
  const projVec = new T.Vector3();

  function requestFrame() {
    if (!disposed && !frameId && !document.hidden) {
      lastNow = performance.now();
      frameId = requestAnimationFrame(tick);
    }
  }

  function tick(now) {
    frameId = 0;
    if (disposed || document.hidden) return;

    const dt = Math.min(0.05, Math.max(0.001, (now - lastNow) / 1000));
    lastNow = now;
    const reduced = prefersReducedMotion();
    let moving = false;

    const camLambda = reduced ? 99 : 8.5;
    camPos.x = T.MathUtils.damp(camPos.x, camTargetPos.x, camLambda, dt);
    camPos.y = T.MathUtils.damp(camPos.y, camTargetPos.y, camLambda, dt);
    camPos.z = T.MathUtils.damp(camPos.z, camTargetPos.z, camLambda, dt);
    camLook.x = T.MathUtils.damp(camLook.x, camTargetLook.x, camLambda, dt);
    camLook.y = T.MathUtils.damp(camLook.y, camTargetLook.y, camLambda, dt);
    camLook.z = T.MathUtils.damp(camLook.z, camTargetLook.z, camLambda, dt);
    camera.position.copy(camPos);
    camera.lookAt(camLook);
    if (camPos.distanceToSquared(camTargetPos) > 0.0001 || camLook.distanceToSquared(camTargetLook) > 0.0001) {
      moving = true;
    }

    const targetDim = layer === 1 ? 0 : 1;
    dimLevel = T.MathUtils.damp(dimLevel, targetDim, reduced ? 99 : 7.5, dt);
    if (Math.abs(dimLevel - targetDim) > 0.002) moving = true;

    const cabTargetZ = -2.25 - dimLevel * 1.45;
    cab.cabinet.position.z = T.MathUtils.damp(cab.cabinet.position.z, cabTargetZ, 8, dt);

    const p = THEME_PALETTES[theme];
    const dimFactor = T.MathUtils.lerp(1, p.cabinetDim, dimLevel);
    const bgColorObj = scene.background;
    cab.drawers.forEach(d => {
      if (!d.group.visible) return;
      const isFocused = d.artistIndex === artistIndex;
      const isHover = layer === 1 && d.artistIndex === hoveredArtistIndex && !isFocused;
      const pull = isFocused ? (layer === 1 ? 0.36 : 0.68) : isHover ? 0.11 : 0;
      const targetZ = d.baseZ + pull;
      d.currentZ = T.MathUtils.damp(d.currentZ, targetZ, reduced ? 99 : 11, dt);
      d.group.position.z = d.currentZ;
      if (Math.abs(d.currentZ - targetZ) > 0.001) moving = true;

      const targetGlow = isFocused ? (layer === 1 ? 1.05 : 0.25) : isHover ? 0.45 : 0.0;
      const gMat = d.lightguide.material;
      gMat.emissiveIntensity = T.MathUtils.damp(gMat.emissiveIntensity, targetGlow, 12, dt);
      gMat.opacity = T.MathUtils.damp(gMat.opacity, targetGlow > 0.05 ? 0.95 : 0.12, 12, dt);

      d.plate.material.color.setScalar(isFocused && layer === 1 ? 1 : dimFactor);
      for (const spGroup of d.spines) {
        if (!spGroup.visible || !spGroup.userData.baseColor) continue;
        spGroup.userData.mat.color.copy(spGroup.userData.baseColor).lerp(bgColorObj, dimLevel * 0.74);
      }
    });

    const targetShelfPresence = layer === 2 ? 1 : 0;
    shelfPresence = T.MathUtils.damp(shelfPresence, targetShelfPresence, reduced ? 99 : 9, dt);
    if (Math.abs(shelfPresence - targetShelfPresence) > 0.002) moving = true;

    shelfObj.shelf.visible = shelfPresence > 0.015;
    shelfObj.shelf.position.z = T.MathUtils.lerp(0.65, 1.85, shelfPresence);
    shelfObj.shelf.position.y = T.MathUtils.lerp(-0.35, 0.28, shelfPresence);

    if (shelfObj.shelf.visible) {
      let focusedCaseX = 0;
      for (const c of shelfObj.cases) {
        if (!c.visible) continue;
        const d = c.userData.targetOffset ?? 0;
        const absD = Math.abs(d);
        const isSel = d === 0;
        if (isSel) focusedCaseX = c.position.x;

        const tx = d * 0.82 + (d === 0 ? 0 : Math.sign(d) * 0.24);
        const ty = 0.78 + (isSel ? 0.16 : absD === 1 ? 0.045 : 0);
        const tz = (isSel ? 0.52 : absD === 1 ? 0.12 : -absD * 0.08);
        const tryVal = isSel ? 0.06 : (d < 0 ? 0.84 : -0.84);
        const ts = isSel ? 1.05 : Math.max(0.84, 0.92 - absD * 0.03);

        const k = reduced ? 99 : 11.5;
        c.position.x = T.MathUtils.damp(c.position.x, tx, k, dt);
        c.position.y = T.MathUtils.damp(c.position.y, ty, k, dt);
        c.position.z = T.MathUtils.damp(c.position.z, tz, k, dt);
        c.rotation.y = T.MathUtils.damp(c.rotation.y, tryVal, k, dt);
        const sc = T.MathUtils.damp(c.scale.x, ts, k, dt);
        c.scale.setScalar(sc);

        const targetClarity = isSel ? 1 : 0;
        c.userData.clarity = T.MathUtils.damp(c.userData.clarity, targetClarity, reduced ? 99 : 14, dt);
        const fm = c.userData.frontGlassMat;
        fm.roughness = T.MathUtils.lerp(0.38, 0.04, c.userData.clarity);
        fm.opacity = T.MathUtils.lerp(theme === 'dark' ? 0.28 : 0.34, 0.10, c.userData.clarity);

        c.userData.tab.visible = isSel;

        if (
          Math.abs(c.position.x - tx) > 0.002 ||
          Math.abs(c.position.z - tz) > 0.002 ||
          Math.abs(c.rotation.y - tryVal) > 0.002 ||
          Math.abs(c.userData.clarity - targetClarity) > 0.005
        ) {
          moving = true;
        }
      }
      if (shelfObj.focusGlowStrip) {
        shelfObj.focusGlowStrip.position.x = T.MathUtils.damp(shelfObj.focusGlowStrip.position.x, focusedCaseX, 12, dt);
      }
    }

    const targetDock = layer === 3 && !!loadedAlbum ? 1 : 0;
    dockPresence = T.MathUtils.damp(dockPresence, targetDock, reduced ? 99 : (targetDock ? 9.5 : 22), dt);
    deck.dock.visible = layer === 3 && dockPresence > 0.05;
    deck.dock.position.y = T.MathUtils.lerp(-0.42, 0, dockPresence);
    deck.dock.position.x = T.MathUtils.lerp(-2.25, -1.86, dockPresence);
    if (Math.abs(dockPresence - targetDock) > 0.002) moving = true;

    if (loadAnim) {
      const progress = T.MathUtils.clamp((now - loadAnim.started) / loadAnim.duration, 0, 1);
      deck.setLoadProgress(progress);
      if (progress >= 1) {
        const anim = loadAnim;
        loadAnim = null;
        if (!anim.committed) {
          anim.committed = true;
          anim.onCommit?.(anim.token);
        }
      } else {
        moving = true;
      }
    }

    const targetSpin = playing && !loadAnim && !!loadedAlbum ? 3.2 : 0;
    discSpinSpeed = T.MathUtils.damp(discSpinSpeed, targetSpin, 4.2, dt);
    if (discSpinSpeed > 0.01) {
      deck.discSpinGroup.rotation.z -= discSpinSpeed * dt;
      moving = true;
    }

    const ledTarget = loadAnim ? 1.5 : playing ? 1.2 : 0.18;
    deck.ledActiveMat.emissiveIntensity = T.MathUtils.damp(deck.ledActiveMat.emissiveIntensity, ledTarget, 8, dt);
    deck.chamberGlowMat.emissiveIntensity = T.MathUtils.damp(
      deck.chamberGlowMat.emissiveIntensity,
      playing ? 1.05 : layer === 3 ? 0.65 : 0.25,
      6,
      dt
    );
    deck.chamberLight.intensity = T.MathUtils.damp(
      deck.chamberLight.intensity,
      playing ? (theme === 'dark' ? 0.42 : 0.20) : (theme === 'dark' ? 0.24 : 0.10),
      6,
      dt
    );

    if (keyPressAt) {
      const elapsed = now - keyPressAt;
      if (elapsed < 180) {
        const push = Math.sin((elapsed / 180) * Math.PI) * 0.026;
        deck.playKey.position.z = 0.365 - push;
        moving = true;
      } else {
        deck.playKey.position.z = 0.365;
        keyPressAt = 0;
      }
    }

    renderer.render(scene, camera);

    if (onFrameOverlay) {
      let hasAnchor = false;
      if (layer === 1) {
        const focusedDrawer = cab.drawers.find(d => d.group.visible && d.artistIndex === artistIndex);
        if (focusedDrawer) {
          projVec.set(-2.14, 0, 0.08);
          focusedDrawer.group.localToWorld(projVec);
          hasAnchor = true;
        }
      } else if (layer === 2) {
        const selCase = shelfObj.cases.find(c => c.visible && c.userData.albumId === selectedAlbumId);
        if (selCase) {
          projVec.set(-0.62, -0.32, 0.06);
          selCase.localToWorld(projVec);
          hasAnchor = true;
        }
      } else if (layer === 3) {
        projVec.set(-0.88, 0.96, 0.36);
        deck.body.localToWorld(projVec);
        hasAnchor = true;
      }

      if (hasAnchor) {
        projVec.project(camera);
        onFrameOverlay({
          visible: projVec.z < 1,
          nx: projVec.x * 0.5 + 0.5,
          ny: 0.5 - projVec.y * 0.5,
        });
      } else {
        onFrameOverlay({ visible: false, nx: 0.5, ny: 0.5 });
      }
    }

    if (moving) requestFrame();
  }

  // ---- 射线拾取 ----
  const raycaster = new T.Raycaster();
  const pointer = new T.Vector2();

  function setRay(clientX, clientY) {
    const rect = stage.getBoundingClientRect();
    if (!rect.width || !rect.height) return false;
    pointer.x = ((clientX - rect.left) / rect.width) * 2 - 1;
    pointer.y = 1 - ((clientY - rect.top) / rect.height) * 2;
    raycaster.setFromCamera(pointer, camera);
    return true;
  }

  function pickAt(clientX, clientY) {
    if (!setRay(clientX, clientY)) return null;

    if (layer === 1) {
      const panels = cab.drawers.filter(d => d.group.visible).map(d => d.hitPanel);
      const hit = raycaster.intersectObjects(panels, false)[0];
      if (hit && hit.object.userData.artistIndex >= 0) {
        return { type: 'artist', index: hit.object.userData.artistIndex };
      }
      return null;
    }

    if (layer === 2) {
      const activeCases = shelfObj.cases.filter(c => c.visible);
      const hitCase = raycaster.intersectObjects(activeCases, true)[0];
      if (hitCase) {
        let cur = hitCase.object;
        while (cur && !cur.userData?.albumId) cur = cur.parent;
        if (cur?.userData?.albumId) {
          return { type: 'album', albumId: cur.userData.albumId };
        }
      }
      const hitDeck = raycaster.intersectObject(deck.unit, true)[0];
      if (hitDeck) return { type: 'deck' };
      return null;
    }

    if (layer === 3) {
      const hitKey = raycaster.intersectObject(deck.playKey, true)[0];
      if (hitKey) return { type: 'deckCommand', command: 'togglePlay' };
      return null;
    }

    return null;
  }

  function handleResize() {
    const w = stage.clientWidth;
    const h = stage.clientHeight;
    if (!w || !h) return;
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
    updateCameraTargets();
    requestFrame();
  }

  const resizeObserver = new ResizeObserver(handleResize);
  resizeObserver.observe(stage);

  const onVisChange = () => {
    if (!document.hidden) requestFrame();
  };
  document.addEventListener('visibilitychange', onVisChange);

  const onContextLost = e => {
    e.preventDefault();
    cancelAnimationFrame(frameId);
    frameId = 0;
  };
  const onContextRestored = () => requestFrame();
  renderer.domElement.addEventListener('webglcontextlost', onContextLost);
  renderer.domElement.addEventListener('webglcontextrestored', onContextRestored);

  handleResize();

  return {
    setState,
    setTheme,
    setPlaying,
    setHoverArtist,
    startLoadDisc,
    syncLoadedAlbum,
    pressDeckKey,
    pickAt,
    destroy() {
      disposed = true;
      cancelAnimationFrame(frameId);
      resizeObserver.disconnect();
      document.removeEventListener('visibilitychange', onVisChange);
      renderer.domElement.removeEventListener('webglcontextlost', onContextLost);
      renderer.domElement.removeEventListener('webglcontextrestored', onContextRestored);

      for (const entry of coverCache.values()) {
        entry.fallback?.dispose();
        entry.cover?.dispose();
      }
      coverCache.clear();
      portraitCache.clear();

      const disposables = new Set([deck.playTex, deck.pauseTex]);
      scene.traverse(obj => {
        if (!obj.isMesh) return;
        if (obj.geometry) disposables.add(obj.geometry);
        const ms = Array.isArray(obj.material) ? obj.material : [obj.material];
        for (const m of ms) {
          if (!m) continue;
          if (m.map) disposables.add(m.map);
          disposables.add(m);
        }
      });
      for (const res of disposables) res.dispose?.();
      clearTimeout(prefetchTimer);
      mats.disposeTextures();
      envTargets.dark?.dispose();
      envTargets.light?.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    },
  };
}
