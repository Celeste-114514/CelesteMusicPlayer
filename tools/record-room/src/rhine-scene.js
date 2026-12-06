// 三层唱片室统一 3D 场景与相机/动效协调器（Rhine 风格重设计）
// 核心原则：
// 1. 三层处于同一个物理空间（后方直立档案柜 + 前景展阅导轨 + 右侧立式透明橱窗 CD 机），零 visible=false 硬切。
// 2. 临界阻尼相机插值，支持快速打断、窗口缩放自适应与减少动态效果。
// 3. 排序重排基于稳定 albumId 追踪实体，直接从当前姿态平滑滑入新槽位。
// 4. 实时支持暗夜/日间双主题切换，无需重建 WebGL 上下文。

import * as T from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import {
  VISIBLE_DRAWERS,
  ALBUM_POOL_SIZE,
  MAX_SPINES,
  THEME_PALETTES,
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
  renderer.toneMappingExposure = 1.06;
  renderer.outputColorSpace = T.SRGBColorSpace;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = T.PCFShadowMap;
  stage.prepend(renderer.domElement);

  const scene = new T.Scene();
  const pal0 = THEME_PALETTES[theme];
  scene.background = new T.Color(pal0.bg);
  scene.fog = new T.Fog(pal0.fog, 11, 29);

  // 环境 IBL（RoomEnvironment 保证玻璃与拉丝金属有真实亮边）
  const pmrem = new T.PMREMGenerator(renderer);
  const envRoom = new RoomEnvironment();
  const envRT = pmrem.fromScene(envRoom, 0.036);
  scene.environment = envRT.texture;
  scene.environmentIntensity = pal0.envInt;
  envRoom.dispose();
  pmrem.dispose();

  const camera = new T.PerspectiveCamera(27, 1, 0.2, 80);

  // ---- 光照系统（统一受双主题控制） ----
  const ambient = new T.HemisphereLight(pal0.ambientSky, pal0.ambientGround, pal0.ambientInt);
  scene.add(ambient);

  const keyLight = new T.DirectionalLight(pal0.keyColor, pal0.keyInt);
  keyLight.position.set(-4.8, 8.2, 7.6);
  keyLight.castShadow = true;
  keyLight.shadow.mapSize.set(1024, 1024);
  keyLight.shadow.bias = -0.00035;
  keyLight.shadow.normalBias = 0.018;
  keyLight.shadow.radius = 3;
  Object.assign(keyLight.shadow.camera, { left: -7.5, right: 7.5, top: 6.5, bottom: -2.5, near: 2, far: 26 });
  scene.add(keyLight);

  const fillLight = new T.DirectionalLight(pal0.fillColor, pal0.fillInt);
  fillLight.position.set(5.4, 4.2, 5.0);
  scene.add(fillLight);

  const rimLight = new T.DirectionalLight(pal0.rimColor, pal0.rimInt);
  rimLight.position.set(3.2, 5.0, -6.5);
  scene.add(rimLight);

  // ---- 统一物理世界 ----
  const world = new T.Group();
  scene.add(world);

  const mats = createMaterials(theme);

  // 桌面与空间底面
  const floorMat = new T.MeshStandardMaterial({ color: pal0.floor, roughness: 0.90, metalness: 0.04 });
  const floor = new T.Mesh(new T.PlaneGeometry(70, 70), floorMat);
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = -0.01;
  floor.receiveShadow = true;
  world.add(floor);

  // 前景桌面（承载第二层展阅轨和右侧立式 CD 机）
  const deskMesh = new T.Mesh(new T.BoxGeometry(16, 0.08, 3.2), mats.desk);
  deskMesh.position.set(0.9, -0.04, 1.95);
  deskMesh.receiveShadow = true;
  world.add(deskMesh);

  // 1. 后方直立艺术家抽屉柜（略偏右，给左侧 HUD 与 A-Z 留出清爽留白）
  const cab = buildArtistCabinet(world, mats);
  cab.cabinet.position.set(0.85, 0, -2.25);
  cab.cabinet.rotation.y = -0.14;

  // 2. 前景左侧第二层展阅架（抬升略微避开左下 HUD，与右侧 CD 机留出清晰呼吸间距）
  const shelfObj = buildAlbumShelf(world, mats);
  shelfObj.shelf.position.set(-0.55, 0.28, 1.85);
  shelfObj.shelf.rotation.y = 0.04;

  // 3. 右侧立式透明橱窗 CD 机（始终存在于空间中，第二层完整同框、第三层居中特写）
  const deck = buildVerticalDeck(world, mats);
  deck.deckRoot.position.set(4.05, 0.24, 1.75);
  deck.deckRoot.rotation.y = -0.18;

  // 开启投影
  world.traverse(obj => {
    if (!obj.isMesh) return;
    const isTrans = obj.material?.transparent || obj.material?.visible === false;
    obj.castShadow = !isTrans;
    obj.receiveShadow = true;
  });

  // 收集柜体内部可压暗材质（用于进入第 2/3 层时自然退暗）
  const cabinetDimTargets = [];
  cab.cabinet.traverse(obj => {
    if (!obj.isMesh || !obj.material) return;
    if (obj.material.visible === false || obj.material.transparent) return;
    const mat = obj.material;
    if (!cabinetDimTargets.includes(mat)) cabinetDimTargets.push(mat);
  });

  // ---- 纹理缓存（封面 + 艺术家头像） ----
  const texLoader = new T.TextureLoader();
  texLoader.setCrossOrigin('anonymous');
  const coverCache = new Map();     // albumId -> { fallback, cover, loaded }
  const portraitCache = new Map();  // artistId -> Promise<HTMLImageElement | null>

  function getPortrait(artist) {
    if (!artist) return Promise.resolve(null);
    if (portraitCache.has(artist.artistId)) return portraitCache.get(artist.artistId);

    const loadImg = url => new Promise(resolve => {
      if (!url) { resolve(null); return; }
      const img = new Image();
      img.crossOrigin = 'anonymous';
      img.onload = () => resolve(img);
      img.onerror = () => resolve(null);
      img.src = url;
    });

    const firstCover = artist.albums.find(a => a.cover)?.cover || null;
    const p = loadImg(artist.avatar).then(img => img || (disposed ? null : loadImg(firstCover)));
    if (portraitCache.size >= 80) {
      portraitCache.delete(portraitCache.keys().next().value);
    }
    portraitCache.set(artist.artistId, p);
    return p;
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
      fallback.anisotropy = 4;
      entry = { fallback, cover: null, loaded: false, fallbackTheme: theme };
      coverCache.set(album.albumId, entry);

      if (album.cover) {
        entry.cover = texLoader.load(
          album.cover,
          tex => {
            if (disposed || coverCache.get(album.albumId) !== entry) {
              tex.dispose();
              return;
            }
            tex.colorSpace = T.SRGBColorSpace;
            tex.anisotropy = 8;
            entry.loaded = true;
            // 更新场景中所有绑定了该 albumId 的封面表面
            for (const c of shelfObj.cases) {
              if (c.userData.cover.userData.boundAlbumId === album.albumId) {
                c.userData.cover.material.map = tex;
                c.userData.cover.material.needsUpdate = true;
              }
            }
            if (deck.dockedCase.userData.cover.userData.boundAlbumId === album.albumId) {
              deck.dockedCase.userData.cover.material.map = tex;
              deck.dockedCase.userData.cover.material.needsUpdate = true;
            }
            if (deck.discFace.userData.boundAlbumId === album.albumId) {
              deck.discFace.material.map = tex;
              deck.discFace.material.needsUpdate = true;
            }
            requestFrame();
          },
          undefined,
          () => {
            if (entry.cover) { entry.cover.dispose(); entry.cover = null; }
          }
        );
      }
    } else if (!entry.loaded && entry.fallbackTheme !== theme) {
      drawFallbackCover(entry.fallback.image.getContext('2d'), album, artistName, 512, 512, theme);
      entry.fallback.needsUpdate = true;
      entry.fallbackTheme = theme;
    }

    surfaceMesh.material.map = entry.loaded && entry.cover ? entry.cover : entry.fallback;
    surfaceMesh.material.needsUpdate = true;
  }

  function trimCoverCache() {
    if (coverCache.size <= 48) return;
    const activeIds = new Set();
    for (const c of shelfObj.cases) {
      if (c.visible && c.userData.albumId) activeIds.add(c.userData.albumId);
    }
    if (loadedAlbum?.albumId) activeIds.add(loadedAlbum.albumId);
    for (const [id, entry] of coverCache) {
      if (coverCache.size <= 36) break;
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

  // 装载动画状态（带 token 防止打断错乱）
  let loadAnim = null; // { token, started, duration, onCommit, committed }

  // 空间过渡状态
  let dimLevel = 0;
  let shelfPresence = 0; // 0 = 收回柜内方向, 1 = 展开就位
  let dockPresence = 0;  // 0 = 隐藏, 1 = 第三层停靠就位

  // 相机状态（阻尼插值）
  const camPos = new T.Vector3(-0.2, 2.55, 7.2);
  const camLook = new T.Vector3(0.25, 2.15, -1.6);
  const camTargetPos = new T.Vector3(-0.2, 2.55, 7.2);
  const camTargetLook = new T.Vector3(0.25, 2.15, -1.6);
  let camInitialized = false;

  // 缓存第一层抽屉头像绘制状态
  const slotRenderedKey = Array(VISIBLE_DRAWERS).fill('');

  // ---- 刷新第一层虚拟抽屉窗口 ----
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

      // 更新内部实体唱片盒侧脊（按真实专辑数，限制 2..MAX_SPINES）
      const spineCount = Math.max(2, Math.min(MAX_SPINES, entry.albums.length));
      const baseColor = new T.Color(entry.tint || '#78848a');
      const hsl = { h: 0, s: 0, l: 0 };
      baseColor.getHSL(hsl);
      const step = (d.spineBayW - 0.12) / Math.max(10, spineCount);
      const startX = d.spineOriginX - (spineCount - 1) * step * 0.5;

      d.spines.forEach((sp, k) => {
        sp.visible = k < spineCount;
        if (!sp.visible) return;
        const c = new T.Color().setHSL(
          (hsl.h + ((k % 3) - 1) * 0.018 + 1) % 1,
          T.MathUtils.clamp(hsl.s * (theme === 'dark' ? 1.05 : 0.85), 0.12, 0.55),
          T.MathUtils.clamp(hsl.l + (k % 4) * 0.032 + (theme === 'light' ? 0.14 : -0.04), 0.22, 0.78)
        );
        sp.material.color.copy(c);
        sp.userData.baseColor = c.clone();
        const hScale = 0.94 + ((k * 37) % 6) * 0.015;
        const wScale = Math.min(1.1, (step * 0.78) / 0.085);
        sp.scale.set(wScale, hScale, 0.96 + ((k * 19) % 4) * 0.015);
        sp.position.set(startX + k * step, -0.01 - (1 - hScale) * 0.16, -0.22 + ((k % 3) - 1) * 0.008);
      });
    });
  }

  // ---- 刷新第二层专辑池（按稳定 albumId 复用，保证排序平滑重排！） ----
  function syncAlbumPool(spawnFromDrawer = false) {
    const artist = artists[artistIndex];
    if (!artist || !currentAlbums.length) {
      shelfObj.cases.forEach(c => { c.visible = false; c.userData.albumId = null; });
      return;
    }

    const selIdx = Math.max(0, currentAlbums.findIndex(a => a.albumId === selectedAlbumId));
    selectedAlbumId = currentAlbums[selIdx].albumId;

    // 确定窗口内可见的专辑（视野内左 2 + 中 1 + 右 2 = 5 张主力展示，外侧缓冲不撞右侧 CD 机）
    const maxLeft = 2;
    const maxRight = 2;
    const desired = [];
    for (let d = -maxLeft; d <= maxRight; d++) {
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
          // 从后方抽屉紧凑叠放状态展开出来
          c.position.set(offset * 0.12, 0.72, -1.65);
          c.rotation.set(0, 1.32, 0);
          c.scale.setScalar(0.76);
        } else {
          // 滚轮滑入：从同侧边缘候场位进入
          const edgeSign = offset === 0 ? 1 : Math.sign(offset);
          c.position.set(edgeSign * 3.85, 0.72, -0.35);
          c.rotation.set(0, edgeSign * -0.92, 0);
          c.scale.setScalar(0.86);
        }
      }

      c.userData.targetOffset = offset;
      c.userData.spine.material.color.set(album.tint || '#78848a');
      bindCoverTexture(c.userData.cover, album, artist.name);

      if (isNew) byAlbumId.set(album.albumId, c);
    }

    // 隐藏未被分配的槽位
    for (const c of freeCases) {
      c.visible = false;
      c.userData.albumId = null;
    }

    trimCoverCache();
  }

  // ---- 计算各层镜头构图（自适应宽/窄屏幕，确保任何元素不被 HUD 遮挡或裁切） ----
  function updateCameraTargets() {
    const aspect = camera.aspect || 1.6;
    const narrow = aspect < 1.45 ? (1.45 - aspect) * 2.8 : 0;

    if (layer === 1) {
      // 层 1：完整直视直立档案柜（上下留呼吸边，左下让给滚动编号，右侧隐约可见立式 CD 机）
      camTargetPos.set(-0.25, 2.38, 10.15 + narrow * 2.4);
      camTargetLook.set(0.32, 2.08, -2.0);
    } else if (layer === 2) {
      // 层 2：左中 60% 展阅架 + 右 38% 完整立式 CD 机（含右侧旋钮控制柱），两者间留足呼吸缝隙
      camTargetPos.set(1.42, 2.15, 11.95 + narrow * 2.8);
      camTargetLook.set(1.55, 1.15, 1.75);
    } else {
      // 层 3：聚焦右侧立式透明橱窗 CD 机与左侧停靠专辑盒，右侧 35% 留给 Tab Mode 曲目游标尺
      camTargetPos.set(3.95, 1.88, 9.05 + narrow * 2.2);
      camTargetLook.set(4.38, 1.32, 1.72);
    }

    if (!camInitialized || prefersReducedMotion()) {
      camPos.copy(camTargetPos);
      camLook.copy(camTargetLook);
      camInitialized = true;
    }
  }

  // ---- 主题切换（零重建实时同步材质、灯光、雾效与抽屉铭牌） ----
  function setTheme(nextMode) {
    const m = nextMode === 'light' ? 'light' : 'dark';
    if (m === theme) return;
    theme = m;
    const p = THEME_PALETTES[theme];

    scene.background.setHex(p.bg);
    scene.fog.color.setHex(p.fog);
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

    // 同步未加载封面的占位衬纸和所有第一层抽屉铭牌
    refreshDrawers(true);
    if (layer >= 2) syncAlbumPool(false);
    if (loadedAlbum) {
      bindCoverTexture(deck.dockedCase.userData.cover, loadedAlbum, loadedArtistName);
      bindCoverTexture(deck.discFace, loadedAlbum, loadedArtistName);
    }
    requestFrame();
  }

  // ---- 外部状态驱动 ----
  function setState(next) {
    const prevLayer = layer;
    const prevArtist = artistIndex;

    if (next.artists) artists = next.artists;
    layer = next.layer ?? layer;
    artistIndex = T.MathUtils.clamp(next.artistIndex ?? artistIndex, 0, Math.max(0, artists.length - 1));
    if (Array.isArray(next.sortedAlbums)) currentAlbums = next.sortedAlbums;
    else if (artists[artistIndex]) currentAlbums = artists[artistIndex].albums;

    if (next.selectedAlbumId !== undefined) selectedAlbumId = next.selectedAlbumId;

    // 取消未提交的装载动画（如果退回第一/二层）
    if (layer < 3 && loadAnim && !loadAnim.committed) {
      loadAnim = null;
      if (!loadedAlbum) deck.setLoadProgress(0);
      else deck.setLoadProgress(1);
    }

    refreshDrawers(false);

    if (layer === 2) {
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

    deck.dockedCase.userData.spine.material.color.set(album.tint || '#78848a');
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
    deck.dockedCase.userData.spine.material.color.set(album.tint || '#78848a');
    bindCoverTexture(deck.dockedCase.userData.cover, album, loadedArtistName);
    bindCoverTexture(deck.discFace, album, loadedArtistName);
    deck.setLoadProgress(1);
    requestFrame();
  }

  function setPlaying(isPlaying) {
    playing = !!isPlaying;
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

  // ---- 渲染循环（按需唤醒 + 后台暂停） ----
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

    // 1. 相机阻尼跟随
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

    // 2. 第一层抽屉位置与琥珀光导高亮
    const targetDim = layer === 1 ? 0 : 1;
    dimLevel = T.MathUtils.damp(dimLevel, targetDim, reduced ? 99 : 7.5, dt);
    if (Math.abs(dimLevel - targetDim) > 0.002) moving = true;

    const cabTargetZ = -2.25 - dimLevel * 1.45;
    cab.cabinet.position.z = T.MathUtils.damp(cab.cabinet.position.z, cabTargetZ, 8, dt);

    // 压暗背景柜体材质（铭牌与侧脊同步温柔退入景深，绝不抢前景封面）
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

      // 光导条发光
      const targetGlow = isFocused ? (layer === 1 ? 0.95 : 0.25) : isHover ? 0.45 : 0.0;
      const gMat = d.lightguide.material;
      gMat.emissiveIntensity = T.MathUtils.damp(gMat.emissiveIntensity, targetGlow, 12, dt);
      gMat.opacity = T.MathUtils.damp(gMat.opacity, targetGlow > 0.05 ? 0.95 : 0.12, 12, dt);

      // 铭牌与内部侧脊在第二/三层同步柔和沉入景深
      d.plate.material.color.setScalar(isFocused && layer === 1 ? 1 : dimFactor);
      for (const sp of d.spines) {
        if (!sp.visible || !sp.userData.baseColor) continue;
        sp.material.color.copy(sp.userData.baseColor).lerp(bgColorObj, dimLevel * 0.72);
      }
    });

    // 3. 第二层展阅架与专辑盒动画（含肩部抬起、磨砂→高透揭示、排序平滑滑位）
    const targetShelfPresence = layer === 2 ? 1 : 0;
    shelfPresence = T.MathUtils.damp(shelfPresence, targetShelfPresence, reduced ? 99 : 9, dt);
    if (Math.abs(shelfPresence - targetShelfPresence) > 0.002) moving = true;

    shelfObj.shelf.visible = shelfPresence > 0.015;
    shelfObj.shelf.position.z = T.MathUtils.lerp(0.65, 1.85, shelfPresence);
    shelfObj.shelf.position.y = T.MathUtils.lerp(-0.35, 0.28, shelfPresence);

    if (shelfObj.shelf.visible) {
      for (const c of shelfObj.cases) {
        if (!c.visible) continue;
        const d = c.userData.targetOffset ?? 0;
        const absD = Math.abs(d);
        const isSel = d === 0;

        // 选中项正对抬出，邻片形成优雅的 Rhine 肩部弧线，其余侧转 ~49°
        const tx = d * 0.80 + (d === 0 ? 0 : Math.sign(d) * 0.24);
        const ty = 0.76 + (isSel ? 0.16 : absD === 1 ? 0.045 : 0);
        const tz = (isSel ? 0.52 : absD === 1 ? 0.12 : -absD * 0.08);
        const tryVal = isSel ? 0.06 : (d < 0 ? 0.84 : -0.84);
        const ts = isSel ? 1.04 : Math.max(0.84, 0.92 - absD * 0.03);

        const k = reduced ? 99 : 11.5;
        c.position.x = T.MathUtils.damp(c.position.x, tx, k, dt);
        c.position.y = T.MathUtils.damp(c.position.y, ty, k, dt);
        c.position.z = T.MathUtils.damp(c.position.z, tz, k, dt);
        c.rotation.y = T.MathUtils.damp(c.rotation.y, tryVal, k, dt);
        const sc = T.MathUtils.damp(c.scale.x, ts, k, dt);
        c.scale.setScalar(sc);

        // 磨砂 → 高透清晰揭示（~220ms 轻快顺滑，绝不阻塞）
        const targetClarity = isSel ? 1 : 0;
        c.userData.clarity = T.MathUtils.damp(c.userData.clarity, targetClarity, reduced ? 99 : 14, dt);
        const fm = c.userData.frontGlassMat;
        fm.roughness = T.MathUtils.lerp(0.42, 0.05, c.userData.clarity);
        fm.opacity = T.MathUtils.lerp(theme === 'dark' ? 0.30 : 0.36, 0.12, c.userData.clarity);

        // 顶部琥珀索引嵌片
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
    }

    // 4. 第三层：停靠专辑盒 + 光学 CD 机装载 + 真实旋转惯性
    const targetDock = layer === 3 && !!loadedAlbum ? 1 : 0;
    dockPresence = T.MathUtils.damp(dockPresence, targetDock, reduced ? 99 : (targetDock ? 9.5 : 22), dt);
    deck.dock.visible = layer === 3 && dockPresence > 0.05;
    deck.dock.position.y = T.MathUtils.lerp(-0.42, 0, dockPresence);
    deck.dock.position.x = T.MathUtils.lerp(-2.25, -1.82, dockPresence);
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

    // 盘片真实惯性加减速旋转（只在宿主确认 playing=true 且已落位时旋转）
    const targetSpin = playing && !loadAnim && !!loadedAlbum ? 3.2 : 0;
    discSpinSpeed = T.MathUtils.damp(discSpinSpeed, targetSpin, 4.2, dt);
    if (discSpinSpeed > 0.01) {
      deck.discSpinGroup.rotation.z -= discSpinSpeed * dt;
      moving = true;
    }

    // CD 机状态灯与内部暖光
    const ledTarget = loadAnim ? 1.4 : playing ? 1.15 : 0.15;
    deck.ledActiveMat.emissiveIntensity = T.MathUtils.damp(deck.ledActiveMat.emissiveIntensity, ledTarget, 8, dt);
    deck.chamberGlowMat.emissiveIntensity = T.MathUtils.damp(
      deck.chamberGlowMat.emissiveIntensity,
      playing ? 0.95 : layer === 3 ? 0.55 : 0.22,
      6,
      dt
    );

    // 实体按键按压反馈
    if (keyPressAt) {
      const elapsed = now - keyPressAt;
      if (elapsed < 180) {
        const push = Math.sin((elapsed / 180) * Math.PI) * 0.028;
        deck.playKey.position.z = 0.335 - push;
        moving = true;
      } else {
        deck.playKey.position.z = 0.335;
        keyPressAt = 0;
      }
    }

    renderer.render(scene, camera);

    // 5. 计算当前聚焦实体的屏幕投影坐标，供 HUD 绘制 Rhine 1px 细引线
    if (onFrameOverlay) {
      let hasAnchor = false;
      if (layer === 1) {
        const focusedDrawer = cab.drawers.find(d => d.group.visible && d.artistIndex === artistIndex);
        if (focusedDrawer) {
          projVec.set(-2.12, 0, 0.08);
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
        projVec.set(-0.85, 0.96, 0.34);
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

  // ---- 射线拾取（稳定返回业务 ID / 命令，不用数组下标硬算） ----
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
      // 优先检测第二层专辑盒
      const activeCases = shelfObj.cases.filter(c => c.visible);
      const hitCase = raycaster.intersectObjects(activeCases, true)[0];
      if (hitCase) {
        let cur = hitCase.object;
        while (cur && !cur.userData?.albumId) cur = cur.parent;
        if (cur?.userData?.albumId) {
          return { type: 'album', albumId: cur.userData.albumId };
        }
      }
      // 点右侧立式 CD 机也可快捷装入当前选中专辑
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

  // ---- 自适应视口与后台节电 ----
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

      const disposables = new Set();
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
      envRT.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    },
  };
}
