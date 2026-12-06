// 三层唱片室高精度工业模型库（Rhine 风格重设计）
// 包含：
// 1. 双主题物理材质套件（Dark 暗夜烟灰观测室 / Light 日间暖瓷实验室）
// 2. 第一层：直立精密艺术家档案柜（7 槽位虚拟抽屉池，保留艺术家小方头像 + 侧脊 + 琥珀光导）
// 3. 第二层：抽出式拉丝金属展阅托轨 + 9 槽位光学磨砂唱片盒池（支持磨砂→高透清晰揭示）
// 4. 第三层：立式透明橱窗光学 CD 机（后仰 8°、透明铰链玻璃门、真实中空圆盘、左侧专辑盒支架）

import * as T from 'three';
import { group, mesh, box, tube, torus, face, roundPanel } from './rhine-parts.js';
import { ink, type } from './rhine-materials.js';

export const VISIBLE_DRAWERS = 7;
export const ALBUM_POOL_SIZE = 9;
export const MAX_SPINES = 16;

const HALF_PI = Math.PI / 2;
const TAU = Math.PI * 2;
const ease = x => x * x * (3 - 2 * x);
const phase = (t, a, b) => ease(T.MathUtils.clamp((t - a) / (b - a), 0, 1));
const mix = T.MathUtils.lerp;

// 双主题调色板（对齐 Rhine-Music-Database Dark 与 RhineLabUI Light）
export const THEME_PALETTES = {
  dark: {
    bg: 0x11181b,
    fog: 0x11181b,
    floor: 0x12191d,
    desk: 0x182126,
    chassis: 0x2a3439,
    chassisDark: 0x1b2327,
    trim: 0x4b585f,
    bevel: 0x7c8a91,
    innerWell: 0x0e1417,
    metal: 0xa6b1b5,
    accent: 0xc5a16b,
    accentEmissive: 0x9b7238,
    glassTint: 0xcbd8de,
    frostColor: 0x8ea0a8,
    caseBack: 0x242d32,
    plateBg: '#1c2429',
    plateAvatarBg: '#273137',
    plateTitle: '#e6e9e2',
    plateSub: '#8e9ba0',
    plateIndex: '#c5a16b',
    plateBorder: 'rgba(197,161,107,0.28)',
    ambientSky: 0x8ea6b8,
    ambientGround: 0x1c1713,
    ambientInt: 0.62,
    keyColor: 0xfff0d9,
    keyInt: 2.15,
    fillColor: 0x9ec0d8,
    fillInt: 0.72,
    rimColor: 0xd9b37c,
    rimInt: 0.85,
    envInt: 0.68,
    shadowOpacity: 0.42,
    cabinetDim: 0.24,
  },
  light: {
    bg: 0xeae5e1,
    fog: 0xeae5e1,
    floor: 0xe5dfd9,
    desk: 0xddd6cc,
    chassis: 0xe5dfd5,
    chassisDark: 0xc8c0b3,
    trim: 0xb6aea0,
    bevel: 0xf4efe7,
    innerWell: 0xc2bab0,
    metal: 0xb4b0a4,
    accent: 0x9b7247,
    accentEmissive: 0x6b4722,
    glassTint: 0xf0eee9,
    frostColor: 0xe4dfd6,
    caseBack: 0xdad3c7,
    plateBg: '#f2eee6',
    plateAvatarBg: '#dcd5c9',
    plateTitle: '#141614',
    plateSub: '#6a675f',
    plateIndex: '#9b7247',
    plateBorder: 'rgba(120,108,92,0.28)',
    ambientSky: 0xfffaf0,
    ambientGround: 0xb8b0a4,
    ambientInt: 0.78,
    keyColor: 0xfff6e8,
    keyInt: 1.85,
    fillColor: 0xdde8ef,
    fillInt: 0.68,
    rimColor: 0xf2dec2,
    rimInt: 0.55,
    envInt: 0.74,
    shadowOpacity: 0.16,
    cabinetDim: 0.52,
  },
};

function makeMaterialSet(initialTheme = 'dark') {
  const p = THEME_PALETTES[initialTheme] || THEME_PALETTES.dark;
  const chassis = new T.MeshStandardMaterial({ color: p.chassis, roughness: 0.44, metalness: 0.28 });
  const chassisDark = new T.MeshStandardMaterial({ color: p.chassisDark, roughness: 0.58, metalness: 0.22 });
  const trim = new T.MeshStandardMaterial({ color: p.trim, roughness: 0.36, metalness: 0.45 });
  const bevel = new T.MeshStandardMaterial({ color: p.bevel, roughness: 0.28, metalness: 0.55 });
  const innerWell = new T.MeshStandardMaterial({ color: p.innerWell, roughness: 0.65, metalness: 0.18 });
  const metal = new T.MeshStandardMaterial({ color: p.metal, roughness: 0.24, metalness: 0.86 });
  const desk = new T.MeshStandardMaterial({ color: p.desk, roughness: 0.72, metalness: 0.06 });
  const caseBack = new T.MeshStandardMaterial({ color: p.caseBack, roughness: 0.52, metalness: 0.12 });
  const accent = new T.MeshStandardMaterial({
    color: p.accent,
    emissive: p.accentEmissive,
    emissiveIntensity: 0.35,
    roughness: 0.34,
    metalness: 0.42,
  });
  const accentGlow = new T.MeshStandardMaterial({
    color: p.accent,
    emissive: p.accent,
    emissiveIntensity: 0.85,
    roughness: 0.28,
    metalness: 0.2,
  });
  const drawerGlass = new T.MeshPhysicalMaterial({
    color: p.frostColor,
    roughness: 0.36,
    metalness: 0.04,
    transparent: true,
    opacity: 0.24,
    clearcoat: 0.9,
    clearcoatRoughness: 0.14,
    depthWrite: false,
  });
  const lidGlass = new T.MeshPhysicalMaterial({
    color: p.glassTint,
    roughness: 0.06,
    metalness: 0.02,
    transparent: true,
    opacity: 0.24,
    clearcoat: 1.0,
    clearcoatRoughness: 0.04,
    depthWrite: false,
  });
  const discSilver = new T.MeshStandardMaterial({
    color: 0xd0d4d6,
    roughness: 0.18,
    metalness: 0.92,
  });
  const discClear = new T.MeshPhysicalMaterial({
    color: 0xe3e7ea,
    roughness: 0.12,
    metalness: 0.1,
    transparent: true,
    opacity: 0.36,
    clearcoat: 1,
    depthWrite: false,
  });

  const set = {
    chassis, chassisDark, trim, bevel, innerWell, metal, desk, caseBack,
    accent, accentGlow, drawerGlass, lidGlass, discSilver, discClear,
    applyTheme(mode) {
      const t = THEME_PALETTES[mode] || THEME_PALETTES.dark;
      chassis.color.setHex(t.chassis);
      chassisDark.color.setHex(t.chassisDark);
      trim.color.setHex(t.trim);
      bevel.color.setHex(t.bevel);
      innerWell.color.setHex(t.innerWell);
      metal.color.setHex(t.metal);
      desk.color.setHex(t.desk);
      caseBack.color.setHex(t.caseBack);
      accent.color.setHex(t.accent);
      accent.emissive.setHex(t.accentEmissive);
      accentGlow.color.setHex(t.accent);
      accentGlow.emissive.setHex(t.accent);
      drawerGlass.color.setHex(t.frostColor);
      drawerGlass.opacity = mode === 'dark' ? 0.22 : 0.30;
      lidGlass.color.setHex(t.glassTint);
      lidGlass.opacity = mode === 'dark' ? 0.24 : 0.20;
    },
  };
  return set;
}

export function createMaterials(initialTheme = 'dark') {
  return makeMaterialSet(initialTheme);
}

// 辅助：齐平金属十字螺钉
function screwPin(parent, mats, x, y, z, r = 0.022, axis = 'z') {
  tube(parent, 'Collar', mats.bevel, x, y, z, r * 1.35, 0.01, axis, 18);
  const off = axis === 'z' ? [0, 0, 0.006] : [0, 0.006, 0];
  tube(parent, 'Screw', mats.metal, x + off[0], y + off[1], z + off[2], r, 0.008, axis, 18);
}

// 辅助：Rhine 风格默认封面占位衬纸
export function drawFallbackCover(ctx, album, artistName, w, h, mode = 'dark') {
  const dark = mode === 'dark';
  ctx.fillStyle = dark ? '#1a2328' : '#e7e1d6';
  ctx.fillRect(0, 0, w, h);

  ctx.strokeStyle = dark ? 'rgba(197,161,107,0.32)' : 'rgba(130,118,100,0.34)';
  ctx.lineWidth = 2;
  ctx.strokeRect(20, 20, w - 40, h - 40);

  // 几何精密圆环纹样
  ctx.strokeStyle = dark ? 'rgba(220,228,230,0.14)' : 'rgba(40,42,38,0.12)';
  ctx.lineWidth = 2;
  for (let i = 0; i < 4; i++) {
    ctx.beginPath();
    ctx.arc(w * 0.64, h * 0.62, 76 + i * 38, 0, TAU);
    ctx.stroke();
  }
  ctx.fillStyle = dark ? '#c5a16b' : '#9b7247';
  ctx.beginPath();
  ctx.arc(w * 0.64, h * 0.62, 20, 0, TAU);
  ctx.fill();

  // 专辑信息丝印
  ctx.fillStyle = dark ? '#c5a16b' : '#9b7247';
  ctx.font = '600 22px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(album?.year ? `EDITION / ${album.year}` : 'CELESTE ARCHIVE', 42, 72, w - 84);

  ctx.fillStyle = dark ? '#e4e7e0' : '#141614';
  ctx.font = '600 42px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(album?.title || '未知专辑'), 42, 134, w - 84);

  ctx.fillStyle = dark ? '#909ca0' : '#66635b';
  ctx.font = '400 26px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(artistName || ''), 42, 180, w - 84);
}

// 绘制第一层抽屉铭牌（保留艺术家小方头像 + 名字 + 专辑数 + 编号）
export function drawDrawerPlate(meshObj, entry, rankIndex, portrait, mode = 'dark', isFocused = false) {
  const tex = meshObj.material.map;
  const cv = tex.image;
  const ctx = cv.getContext('2d');
  const p = THEME_PALETTES[mode] || THEME_PALETTES.dark;
  const W = cv.width, H = cv.height;

  ctx.fillStyle = p.plateBg;
  ctx.fillRect(0, 0, W, H);

  // 细框线
  ctx.strokeStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.lineWidth = isFocused ? 5 : 2;
  ctx.strokeRect(4, 4, W - 8, H - 8);

  if (!entry) {
    tex.needsUpdate = true;
    return;
  }

  // 左侧小方头像框（用户明确要求保留头像）
  const avSize = 180, avX = 34, avY = (H - avSize) / 2;
  ctx.fillStyle = p.plateAvatarBg;
  ctx.fillRect(avX, avY, avSize, avSize);

  if (portrait && portrait.naturalWidth > 0) {
    const sw = portrait.naturalWidth, sh = portrait.naturalHeight;
    const side = Math.min(sw, sh);
    ctx.drawImage(portrait, (sw - side) / 2, (sh - side) / 2, side, side, avX, avY, avSize, avSize);
  } else {
    ctx.fillStyle = p.plateSub;
    ctx.font = '600 78px "Segoe UI","Microsoft YaHei UI",sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const ch = Array.from(String(entry.name || '?').trim())[0] || '?';
    ctx.fillText(ch.toUpperCase(), avX + avSize / 2, avY + avSize / 2 + 4);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
  }
  ctx.strokeStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.lineWidth = 3;
  ctx.strokeRect(avX, avY, avSize, avSize);

  // 右侧排字
  const tx = avX + avSize + 36;
  const maxW = W - tx - 110;

  ctx.fillStyle = p.plateSub;
  ctx.font = '500 34px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(`${entry.albums.length} 张专辑`, tx, 94, maxW);

  ctx.fillStyle = p.plateTitle;
  ctx.font = '600 66px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(entry.name || ''), tx, 186, maxW);

  // 右上编号
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateSub;
  ctx.font = '600 32px "Bahnschrift","Segoe UI",monospace';
  ctx.textAlign = 'right';
  ctx.fillText(`#${String(rankIndex + 1).padStart(2, '0')}`, W - 32, 82);
  ctx.textAlign = 'left';

  tex.needsUpdate = true;
}

// =========================================================================
// 1. 第一层：直立艺术家档案抽屉柜（稳定结构 + 7 抽屉虚拟池）
// =========================================================================
export function buildArtistCabinet(parent, mats) {
  const cabinet = group(parent, 'Artist_Archive_Cabinet');

  const CAB_W = 4.46;
  const CAB_D = 1.38;
  const PLINTH_H = 0.20;
  const DRAWER_PITCH = 0.54;
  const CAB_INNER_H = VISIBLE_DRAWERS * DRAWER_PITCH + 0.16;
  const TOP_Y = PLINTH_H + CAB_INNER_H + 0.08;

  // 底座踢脚（略内收，有落地阴影感）
  box(cabinet, 'Cabinet_Plinth', mats.chassisDark, 0, PLINTH_H / 2, -0.04, CAB_W - 0.14, PLINTH_H, CAB_D - 0.12, 0.018, 2);
  // 底部横梁
  box(cabinet, 'Cabinet_BaseSlab', mats.chassis, 0, PLINTH_H + 0.045, 0, CAB_W + 0.08, 0.09, CAB_D + 0.06, 0.022, 3);
  // 顶板
  box(cabinet, 'Cabinet_TopSlab', mats.chassis, 0, TOP_Y, 0.01, CAB_W + 0.10, 0.11, CAB_D + 0.08, 0.025, 3);
  box(cabinet, 'Cabinet_TopTrim', mats.trim, 0, TOP_Y - 0.06, CAB_D / 2 + 0.03, CAB_W + 0.02, 0.022, 0.025, 0.006, 2);

  // 左右倒角侧壁 + 金属角螺钉
  for (const s of [-1, 1]) {
    box(cabinet, 'Cabinet_SideWall', mats.chassis, s * (CAB_W / 2 + 0.05), PLINTH_H + CAB_INNER_H / 2 + 0.04, 0, 0.12, CAB_INNER_H + 0.12, CAB_D + 0.04, 0.022, 2);
    // 侧壁细导轨凹条
    box(cabinet, 'Cabinet_SideAccent', mats.trim, s * (CAB_W / 2 - 0.02), PLINTH_H + CAB_INNER_H / 2 + 0.04, CAB_D / 2 - 0.02, 0.02, CAB_INNER_H, 0.03, 0.005, 1);
    screwPin(cabinet, mats, s * (CAB_W / 2 + 0.02), TOP_Y + 0.055, CAB_D / 2 - 0.08, 0.024, 'y');
    screwPin(cabinet, mats, s * (CAB_W / 2 + 0.02), TOP_Y + 0.055, -CAB_D / 2 + 0.08, 0.024, 'y');
  }

  // 深色阴影背板
  box(cabinet, 'Cabinet_Back', mats.innerWell, 0, PLINTH_H + CAB_INNER_H / 2 + 0.04, -CAB_D / 2 + 0.04, CAB_W, CAB_INNER_H + 0.04, 0.06, 0.01, 1);

  // 每层分隔细横梁
  for (let i = 0; i <= VISIBLE_DRAWERS; i++) {
    const y = PLINTH_H + 0.10 + i * DRAWER_PITCH;
    box(cabinet, `Shelf_Divider_${i}`, mats.chassisDark, 0, y, -0.02, CAB_W - 0.04, 0.024, CAB_D - 0.06, 0.006, 1);
  }

  // 7 个虚拟抽屉槽位（从上到下排列）
  const drawers = [];
  const DRAWER_W = CAB_W - 0.16;
  const DRAWER_H = 0.44;
  const BASE_Z = CAB_D / 2 - 0.06;

  for (let slot = 0; slot < VISIBLE_DRAWERS; slot++) {
    const rowFromTop = slot;
    const centerY = PLINTH_H + 0.10 + (VISIBLE_DRAWERS - 1 - rowFromTop + 0.5) * DRAWER_PITCH;
    const dGroup = group(cabinet, `Artist_Drawer_${slot}`, 0, centerY, BASE_Z);

    // 抽屉底托与两侧金属伸缩导轨
    box(dGroup, 'Drawer_Bed', mats.chassisDark, 0, -DRAWER_H / 2 + 0.028, -0.44, DRAWER_W - 0.08, 0.04, 0.88, 0.008, 1);
    for (const s of [-1, 1]) {
      box(dGroup, 'Drawer_Rail', mats.metal, s * (DRAWER_W / 2 - 0.02), -0.04, -0.44, 0.024, 0.055, 0.90, 0.006, 1);
      box(dGroup, 'Drawer_EndCap', mats.chassis, s * (DRAWER_W / 2 - 0.025), 0, 0.01, 0.055, DRAWER_H, 0.12, 0.012, 2);
    }

    // 抽屉上下细框
    box(dGroup, 'Drawer_TopBar', mats.trim, 0, DRAWER_H / 2 - 0.018, 0.01, DRAWER_W, 0.036, 0.11, 0.01, 2);
    box(dGroup, 'Drawer_BotBar', mats.trim, 0, -DRAWER_H / 2 + 0.018, 0.01, DRAWER_W, 0.036, 0.11, 0.01, 2);

    // 左边缘 Rhine 琥珀光导条（独立材质以便逐抽屉控制高亮）
    const guideMat = mats.accentGlow.clone();
    guideMat.emissiveIntensity = 0.0;
    guideMat.opacity = 0.15;
    guideMat.transparent = true;
    const lightguide = box(dGroup, 'Drawer_Lightguide', guideMat, -DRAWER_W / 2 - 0.014, 0, 0.05, 0.034, DRAWER_H * 0.72, 0.04, 0.008, 2);

    // 左半区铭牌（宽 1.98，保留头像 + 艺术家名）
    const plateCanvas = document.createElement('canvas');
    plateCanvas.width = 1024;
    plateCanvas.height = 256;
    const plateTex = new T.CanvasTexture(plateCanvas);
    plateTex.colorSpace = T.SRGBColorSpace;
    plateTex.anisotropy = 8;
    const plateMat = new T.MeshStandardMaterial({ map: plateTex, roughness: 0.45, metalness: 0.06 });
    box(dGroup, 'Plate_Mount', mats.chassis, -DRAWER_W * 0.25, 0, 0.045, DRAWER_W * 0.48, DRAWER_H - 0.05, 0.04, 0.01, 2);
    const plate = face(dGroup, 'Artist_Plate', plateMat, -DRAWER_W * 0.25, 0, 0.068, DRAWER_W * 0.465, DRAWER_H - 0.075);

    // 右半区内部唱片盒侧脊槽（16 根实体侧脊，透过磨砂前窗可见）
    const spineBayW = DRAWER_W * 0.46;
    const spineOriginX = DRAWER_W * 0.24;
    box(dGroup, 'Spine_BayBack', mats.innerWell, spineOriginX, 0, -0.52, spineBayW, DRAWER_H - 0.08, 0.04, 0.006, 1);

    const spines = [];
    for (let k = 0; k < MAX_SPINES; k++) {
      const sMat = new T.MeshStandardMaterial({ color: 0x6f7a80, roughness: 0.56, metalness: 0.15 });
      const sp = box(dGroup, `Spine_${k}`, sMat, spineOriginX, -0.01, -0.22, 0.085, DRAWER_H - 0.10, 0.52, 0.008, 1);
      spines.push(sp);
    }

    // 右半区透明磨砂玻璃前窗
    box(dGroup, 'Drawer_FrontGlass', mats.drawerGlass, spineOriginX, 0, 0.056, spineBayW + 0.04, DRAWER_H - 0.06, 0.02, 0.008, 2);

    // 透明拾取热区覆盖整个抽屉正面（保证点击任意位置都精准命中）
    const hitMat = new T.MeshBasicMaterial({ visible: false });
    const hitPanel = box(dGroup, 'Drawer_Hit', hitMat, 0, 0, 0.075, DRAWER_W, DRAWER_H, 0.02);
    hitPanel.userData = { slot, artistIndex: -1 };

    drawers.push({
      slot,
      group: dGroup,
      baseY: centerY,
      baseZ: BASE_Z,
      plate,
      spines,
      spineBayW,
      spineOriginX,
      lightguide,
      hitPanel,
      currentZ: BASE_Z,
      artistIndex: -1,
    });
  }

  return { cabinet, drawers, height: TOP_Y, width: CAB_W };
}

// =========================================================================
// 2. 第二层：抽出后的专辑展阅架 + 9 槽位光学唱片盒池
// =========================================================================
function createAlbumCase(parent, mats, index, withOpenSlot = false) {
  const g = group(parent, `Album_Case_${index}`);
  const W = 1.28, H = 1.26, D = 0.095;

  // 背壳
  box(g, 'Case_Back', mats.caseBack, 0, 0, -D * 0.34, W, H, D * 0.38, 0.016, 2);

  // 左侧彩色盒脊（每张专辑独立色调）
  const spineMat = new T.MeshStandardMaterial({ color: 0x7c868c, roughness: 0.48, metalness: 0.18 });
  const spine = box(g, 'Case_Spine', spineMat, -W / 2 + 0.042, 0, 0, 0.082, H * 0.98, D * 1.02, 0.012, 2);

  // 专辑封面印刷平面（位于磨砂光学前盖之后）
  const coverMat = new T.MeshStandardMaterial({
    color: 0xffffff,
    roughness: 0.44,
    metalness: 0.02,
  });
  const cover = face(g, 'Case_Cover', coverMat, 0.03, 0, D * 0.06, W * 0.89, H * 0.92);

  // 独立光学前盖（支持 Rhine 磨砂 -> 清晰动态过渡！）
  const frontGlassMat = new T.MeshPhysicalMaterial({
    color: 0xdde5e8,
    roughness: 0.42,
    metalness: 0.04,
    transparent: true,
    opacity: 0.30,
    clearcoat: 1.0,
    clearcoatRoughness: 0.06,
    depthWrite: false,
  });
  const frontGlass = box(g, 'Case_FrontGlass', frontGlassMat, 0.02, 0, D * 0.36, W * 0.96, H * 0.97, 0.024, 0.012, 2);

  // 上下左右细金属收边与右上/左下齐平十字螺钉（RhineLabUI 细节）
  box(g, 'Case_RightRail', mats.bevel, W / 2 - 0.014, 0, 0.005, 0.026, H * 0.96, D * 0.96, 0.008, 1);
  if (!withOpenSlot) {
    box(g, 'Case_TopRail', mats.trim, 0, H / 2 - 0.014, 0.005, W * 0.96, 0.024, D * 0.96, 0.008, 1);
  }
  box(g, 'Case_BotRail', mats.trim, 0, -H / 2 + 0.014, 0.005, W * 0.96, 0.024, D * 0.96, 0.008, 1);

  screwPin(g, mats, W / 2 - 0.07, H / 2 - 0.07, D * 0.49, 0.016, 'z');
  screwPin(g, mats, -W / 2 + 0.12, -H / 2 + 0.07, D * 0.49, 0.016, 'z');

  // 顶部左上角 Rhine 琥珀索引嵌片（仅选中项点亮）
  const tabMat = mats.accentGlow.clone();
  const tab = box(g, 'Case_AmberTab', tabMat, -W * 0.28, H / 2 + 0.014, 0.015, 0.22, 0.042, D * 0.92, 0.008, 2);
  tab.visible = false;

  g.userData = {
    poolIdx: index,
    albumId: null,
    spine,
    cover,
    frontGlass,
    frontGlassMat,
    tab,
    clarity: 0, // 0 = 轻磨砂, 1 = 高透清晰
  };
  return g;
}

export function buildAlbumShelf(parent, mats) {
  const shelf = group(parent, 'Album_Display_Shelf');

  // 抽出式展阅导轨底座（拉丝金属 + 磨砂前唇）
  box(shelf, 'Shelf_TrackBase', mats.chassis, 0, 0.07, 0, 6.2, 0.11, 0.92, 0.02, 2);
  box(shelf, 'Shelf_FrontLip', mats.drawerGlass, 0, 0.16, 0.44, 6.18, 0.12, 0.04, 0.01, 2);
  box(shelf, 'Shelf_FrontBevel', mats.bevel, 0, 0.22, 0.44, 6.18, 0.018, 0.045, 0.005, 1);
  box(shelf, 'Shelf_RearLip', mats.trim, 0, 0.14, -0.44, 6.18, 0.10, 0.04, 0.01, 2);
  // 导轨左端琥珀定位标记
  box(shelf, 'Shelf_IndexMarker', mats.accent, -3.08, 0.14, 0.46, 0.04, 0.14, 0.03, 0.006, 1);

  const cases = [];
  for (let i = 0; i < ALBUM_POOL_SIZE; i++) {
    const c = createAlbumCase(shelf, mats, i, false);
    c.visible = false;
    cases.push(c);
  }

  return { shelf, cases };
}

// =========================================================================
// 3. 第三层：立式透明橱窗光学 CD 机 + 真实中空光盘 + 停靠专辑盒
// =========================================================================
function createAnnulusFaceGeometry(innerR, outerR, segments = 96) {
  // 真实镂空中空圆环 + 精准居中正方形 UV 映射，保证专辑封面印刷在圆盘上完全不变形
  const geo = new T.RingGeometry(innerR, outerR, segments, 1);
  const pos = geo.attributes.position;
  const uv = geo.attributes.uv;
  for (let i = 0; i < pos.count; i++) {
    const x = pos.getX(i);
    const y = pos.getY(i);
    uv.setXY(i, 0.5 + x / (outerR * 2), 0.5 + y / (outerR * 2));
  }
  uv.needsUpdate = true;
  return geo;
}

export function buildVerticalDeck(parent, mats) {
  const deckRoot = group(parent, 'Vertical_Optical_Deck');

  // ---- 停靠在 CD 机左侧的专辑盒支架（第三层显露） ----
  const dock = group(deckRoot, 'Docked_Album_Cradle', -1.82, 0, 0.08);
  dock.rotation.y = 0.22;
  box(dock, 'Dock_Foot', mats.chassis, 0, 0.08, 0, 1.48, 0.14, 0.46, 0.025, 2);
  box(dock, 'Dock_FrontLip', mats.drawerGlass, 0, 0.19, 0.14, 1.44, 0.14, 0.04, 0.01, 2);
  box(dock, 'Dock_BackLip', mats.trim, 0, 0.22, -0.14, 1.44, 0.20, 0.04, 0.01, 2);
  const dockedCase = createAlbumCase(dock, mats, 99, true);
  dockedCase.position.set(0, 0.78, 0);
  // 停靠盒盖板保持清晰
  dockedCase.userData.frontGlassMat.roughness = 0.06;
  dockedCase.userData.frontGlassMat.opacity = 0.14;

  // ---- 立式透明橱窗 CD 机本体（微后仰 7.5°，正面直视旋转光盘！） ----
  const unit = group(deckRoot, 'CD_Player_Unit', 0.22, 0, 0);

  // 4 枚 CNC 防震脚钉
  for (const sx of [-0.94, 0.94]) {
    for (const sz of [-0.28, 0.28]) {
      tube(unit, 'IsoFoot', mats.chassisDark, sx, 0.045, sz, 0.11, 0.09, 'y', 28);
      torus(unit, 'IsoFootRing', mats.metal, sx, 0.02, sz, 0.105, 0.012, 'y', 28);
    }
  }

  // 下底座台板
  box(unit, 'Deck_Plinth', mats.chassis, 0, 0.15, 0, 2.34, 0.14, 0.84, 0.03, 3);

  // 微后仰立式机壳主体
  const body = group(unit, 'Deck_TiltedBody', 0, 0.20, 0);
  body.rotation.x = -0.13; // 后仰 ~7.5°，台面视角优雅自然

  const BW = 2.26, BH = 2.16, BD = 0.62;
  const CHAMBER_X = -0.22;
  const CHAMBER_Y = 1.08;
  const CHAMBER_Z = BD / 2;

  // 后主箱体 + 顶部散热斜切面
  box(body, 'Chassis_Main', mats.chassis, 0, BH / 2, -0.06, BW, BH, BD - 0.12, 0.04, 3);
  // 顶部散热微孔阵列
  for (let i = 0; i < 10; i++) {
    box(body, `Vent_${i}`, mats.innerWell, -0.78 + i * 0.14, BH + 0.002, -0.06, 0.06, 0.014, 0.24, 0.004, 1);
  }

  // 右侧控制立柱（旋钮 + 状态指示灯 + 实体播放键）
  const ctrlX = BW / 2 - 0.24;
  box(body, 'Control_Column', mats.chassisDark, ctrlX, BH / 2, 0.14, 0.42, BH - 0.08, 0.34, 0.025, 2);
  box(body, 'Control_Divider', mats.trim, ctrlX - 0.22, BH / 2, 0.20, 0.018, BH - 0.12, 0.24, 0.005, 1);

  // 顶部金属旋钮（借鉴 rhine-cabinet-concept/scene.png）
  tube(body, 'Knob_Base', mats.trim, ctrlX, BH - 0.42, 0.32, 0.13, 0.05, 'z', 36);
  tube(body, 'Knob_Cap', mats.metal, ctrlX, BH - 0.42, 0.37, 0.115, 0.08, 'z', 36);

  // 三颗状态指示灯（中央灯为可动态切换的播放状态灯）
  const ledIdleMat = new T.MeshStandardMaterial({ color: 0x6b6f72, emissive: 0x333638, emissiveIntensity: 0.2, roughness: 0.3 });
  const ledActiveMat = new T.MeshStandardMaterial({ color: 0xc5a16b, emissive: 0xc5a16b, emissiveIntensity: 0.15, roughness: 0.25 });
  const leds = [];
  for (let i = 0; i < 3; i++) {
    const lm = i === 1 ? ledActiveMat : ledIdleMat.clone();
    const lMesh = tube(body, `Status_LED_${i}`, lm, ctrlX, 1.18 - i * 0.16, 0.315, 0.022, 0.02, 'z', 16);
    leds.push({ mesh: lMesh, mat: lm });
  }

  // 机身丝印铭牌
  const badgeMat = new T.MeshBasicMaterial({
    map: ink('Deck_Spec', 256, 128, c => {
      type(c, 'CELESTE', 12, 46, 30, '#a89f90', 700, 'Bahnschrift,Segoe UI,sans-serif');
      type(c, 'OPTICAL CD-01', 12, 84, 18, '#858d90', 500, 'Consolas,monospace');
    }).map,
    transparent: true,
    depthWrite: false,
    toneMapped: false,
  });
  face(body, 'Deck_Badge', badgeMat, ctrlX, 0.62, 0.315, 0.34, 0.17);

  // 下方实体 PLAY / PAUSE 触控琥珀键（支持 3D 射线点击 + 物理按压回弹）
  box(body, 'Key_Recess', mats.innerWell, ctrlX, 0.34, 0.30, 0.28, 0.17, 0.05, 0.015, 2);
  const playKey = group(body, 'Physical_PlayKey', ctrlX, 0.34, 0.335);
  const playKeyCap = box(playKey, 'KeyCap', mats.accent, 0, 0, 0, 0.24, 0.135, 0.06, 0.02, 3);
  playKeyCap.userData.deckCommand = 'togglePlay';

  // ---- 正面圆形光学机芯腔体（镂空面板 + 内部激光滑轨 + 锥形主轴） ----
  const frontPanelGeo = roundPanel(1.72, 1.98, 0.05, [[0, 0, 0.77]], 0.09);
  frontPanelGeo.rotateX(HALF_PI); // 立起来面向 +Z
  mesh(body, 'Front_MachinedPanel', frontPanelGeo, mats.chassis, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.06);

  // 深凹圆形腔底 + 精密外环 + 内阶梯环
  tube(body, 'Chamber_Back', mats.innerWell, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.14, 0.78, 0.04, 'z', 72);
  torus(body, 'Chamber_OuterRing', mats.bevel, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.01, 0.775, 0.022, 'z', 96);
  torus(body, 'Chamber_InnerRing', mats.metal, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.04, 0.70, 0.014, 'z', 72);

  // 双金属激光滑轨 + 读头小车
  for (const sy of [-0.055, 0.055]) {
    box(body, 'Laser_Rail', mats.metal, CHAMBER_X + 0.32, CHAMBER_Y + sy, CHAMBER_Z - 0.10, 0.56, 0.014, 0.014, 0.004, 1);
  }
  box(body, 'Laser_Pickup', mats.trim, CHAMBER_X + 0.36, CHAMBER_Y, CHAMBER_Z - 0.09, 0.12, 0.16, 0.03, 0.01, 1);
  tube(body, 'Laser_Lens', mats.accentGlow, CHAMBER_X + 0.36, CHAMBER_Y, CHAMBER_Z - 0.07, 0.026, 0.015, 'z', 16);

  // 左侧稳压夹臂（呼应 rhine-cabinet-concept/scene.png 的工业机械质感）
  box(body, 'Clamp_Arm', mats.metal, CHAMBER_X - 0.44, CHAMBER_Y, CHAMBER_Z - 0.05, 0.64, 0.12, 0.03, 0.01, 2);

  // 中央主轴与琥珀色压环
  tube(body, 'Spindle_Base', mats.chassis, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.08, 0.17, 0.08, 'z', 48);
  torus(body, 'Spindle_AmberSeal', mats.accent, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.02, 0.115, 0.018, 'z', 48);
  tube(body, 'Spindle_Shaft', mats.metal, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.01, 0.062, 0.08, 'z', 36, 0.072);

  // 腔体底部一条微弱暖琥珀氛围灯带
  const chamberGlowMat = mats.accentGlow.clone();
  chamberGlowMat.emissiveIntensity = 0.45;
  box(body, 'Chamber_AmbientLight', chamberGlowMat, CHAMBER_X, CHAMBER_Y - 0.72, CHAMBER_Z - 0.08, 0.42, 0.018, 0.02, 0.005, 1);

  // ---- 铰链式透明光学玻璃前门（绕左侧铰链打开/合拢） ----
  const doorPivot = group(body, 'Glass_Door_Pivot', CHAMBER_X - 0.84, CHAMBER_Y, CHAMBER_Z + 0.055);
  box(doorPivot, 'Door_Glass', mats.lidGlass, 0.84, 0, 0, 1.68, 1.88, 0.028, 0.016, 2);
  // 玻璃门四周边框与金属铰链
  box(doorPivot, 'Door_LeftEdge', mats.bevel, 0.018, 0, 0, 0.036, 1.88, 0.036, 0.01, 1);
  box(doorPivot, 'Door_RightEdge', mats.bevel, 1.662, 0, 0, 0.036, 1.88, 0.036, 0.01, 1);
  box(doorPivot, 'Door_TopEdge', mats.bevel, 0.84, 0.922, 0, 1.68, 0.036, 0.036, 0.01, 1);
  box(doorPivot, 'Door_BotEdge', mats.bevel, 0.84, -0.922, 0, 1.68, 0.036, 0.036, 0.01, 1);
  for (const hy of [-0.62, 0.62]) {
    tube(doorPivot, 'Door_Hinge', mats.metal, 0, hy, -0.01, 0.026, 0.16, 'y', 18);
  }
  screwPin(doorPivot, mats, 1.56, 0.82, 0.018, 0.02, 'z');
  screwPin(doorPivot, mats, 1.56, -0.82, 0.018, 0.02, 'z');
  screwPin(doorPivot, mats, 0.12, 0.82, 0.018, 0.02, 'z');
  screwPin(doorPivot, mats, 0.12, -0.82, 0.018, 0.02, 'z');

  // ---- 真实中空圆形光盘（放在 body 局部空间，落位即贴合主轴） ----
  const disc = group(body, 'Optical_Disc', CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.01);
  const discSpinGroup = group(disc, 'Optical_Disc_Spinner');

  // 外圈拉丝银反射环（0.565–0.655）
  const outerRingGeo = createAnnulusFaceGeometry(0.565, 0.655, 96);
  mesh(discSpinGroup, 'Disc_SilverRing', outerRingGeo, mats.discSilver, 0, 0, 0.008);
  // 居中封面印刷区（0.155–0.565，真实中空！）
  const discArtMat = new T.MeshStandardMaterial({ color: 0xffffff, roughness: 0.36, metalness: 0.08 });
  const discArtGeo = createAnnulusFaceGeometry(0.155, 0.565, 96);
  const discFace = mesh(discSpinGroup, 'Disc_PrintedArt', discArtGeo, discArtMat, 0, 0, 0.009);
  // 内透明夹紧环（0.088–0.155）
  const clampGeo = createAnnulusFaceGeometry(0.088, 0.155, 64);
  mesh(discSpinGroup, 'Disc_ClampRing', clampGeo, mats.discClear, 0, 0, 0.007);
  // 背面金属读出层
  const backGeo = createAnnulusFaceGeometry(0.088, 0.655, 72);
  backGeo.rotateY(Math.PI);
  mesh(discSpinGroup, 'Disc_ReadoutBack', backGeo, mats.discSilver, 0, 0, -0.008);
  // 激光切割亮边与中心孔环
  torus(discSpinGroup, 'Disc_Edge', mats.discSilver, 0, 0, 0, 0.655, 0.006, 'z', 96);
  torus(discSpinGroup, 'Disc_CenterBore', mats.bevel, 0, 0, 0, 0.088, 0.005, 'z', 48);

  disc.visible = false;

  // 装载轨迹（p ∈ [0, 1]）：
  // 0.00–0.22 玻璃门优雅开启
  // 0.12–0.56 光盘从左侧停靠盒内升起并平滑弧线滑至机芯正前方
  // 0.54–0.80 光盘沉稳推入贴合中央主轴
  // 0.78–1.00 透明玻璃门合拢
  const startLocalX = -2.04;
  const startLocalY = 0.62;
  const startLocalZ = 0.14;

  function setLoadProgress(p) {
    const t = T.MathUtils.clamp(p, 0, 1);
    const openDoor = phase(t, 0.0, 0.24) * (1 - phase(t, 0.78, 1.0));
    doorPivot.rotation.y = -1.04 * openDoor;

    if (t <= 0.01) {
      disc.visible = false;
      return;
    }
    disc.visible = true;
    const rise = phase(t, 0.08, 0.34);
    const travel = phase(t, 0.24, 0.62);
    const seat = phase(t, 0.58, 0.80);

    const x = mix(startLocalX, CHAMBER_X, travel);
    const y = mix(startLocalY, CHAMBER_Y + 0.52, rise) * (1 - travel) + (CHAMBER_Y + 0.28 * Math.sin(travel * Math.PI)) * travel;
    const finalY = mix(y, CHAMBER_Y, seat);
    const zApproach = mix(startLocalZ + 0.35 * Math.sin(travel * Math.PI), CHAMBER_Z + 0.44, travel);
    const z = mix(zApproach, CHAMBER_Z - 0.008, seat);

    disc.position.set(x, finalY, z);
    // 离开盒子时微侧，接近机芯时完全摆正
    disc.rotation.set(0, mix(0.24, 0, travel), 0);
  }

  return {
    deckRoot,
    dock,
    dockedCase,
    unit,
    body,
    disc,
    discSpinGroup,
    discFace,
    doorPivot,
    playKey,
    playKeyCap,
    leds,
    ledActiveMat,
    chamberGlowMat,
    setLoadProgress,
  };
}
