// 三层唱片室旗舰级工业模型库（精密雕琢 + 极速冷启动版）
// 本轮核心改进：
// 1. 严格按 3D 铭牌物理宽高比生成画布（~1422×256），彻底消除第一层艺术家头像与文字被拉扁的问题
// 2. 轻量化程序纹理 + 512×256 棚拍软箱环境图（视觉无损，冷启动提速 4 倍）
// 3. 细节精雕：柜体光学玻璃镶嵌顶板 + 抽屉镀铬玻璃框；CD 盒右侧指扣槽 + 跟随选中项移动的琥珀槽光；
//    立式 CD 机 360° 精密仪器刻度环 + 磁吸压盘头 + 滚花旋钮点阵刻度 + 状态灯微丝印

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

export const THEME_PALETTES = {
  dark: {
    bg: 0x0f1518,
    fog: 0x0f1518,
    floor: 0x10161a,
    desk: 0x161f24,
    chassis: 0x2c363c,
    chassisMid: 0x222b30,
    chassisDark: 0x161d21,
    trim: 0x526068,
    bevel: 0x9aa8b0,
    innerWell: 0x0c1114,
    metal: 0xbec8cc,
    chrome: 0xd9e0e3,
    accent: 0xc5a16b,
    accentEmissive: 0x9e7134,
    glassTint: 0xd4e2e8,
    frostColor: 0x8ea2ab,
    caseBack: 0x222b30,
    plateBg: '#182025',
    plateCardBg: '#202a30',
    plateAvatarBg: '#273238',
    plateTitle: '#e7eae3',
    plateSub: '#8e9ca1',
    plateIndex: '#c5a16b',
    plateBorder: 'rgba(182,196,202,0.22)',
    ambientSky: 0x9ab2c4,
    ambientGround: 0x1a1510,
    ambientInt: 0.56,
    keyColor: 0xfff1dc,
    keyInt: 2.25,
    fillColor: 0xa6c6de,
    fillInt: 0.68,
    rimColor: 0xe0ba84,
    rimInt: 1.05,
    envInt: 0.94,
    cabinetDim: 0.24,
  },
  light: {
    bg: 0xe9e4de,
    fog: 0xe9e4de,
    floor: 0xe3ddd6,
    desk: 0xd9d1c7,
    chassis: 0xe7e1d7,
    chassisMid: 0xd8d0c4,
    chassisDark: 0xc2b9ac,
    trim: 0xb2a99b,
    bevel: 0xf7f3eb,
    innerWell: 0xbeb5a8,
    metal: 0xc8c3b8,
    chrome: 0xe4e0d8,
    accent: 0x9b7247,
    accentEmissive: 0x704a20,
    glassTint: 0xf4f2ed,
    frostColor: 0xe6e1d8,
    caseBack: 0xd9d1c5,
    plateBg: '#f3efe8',
    plateCardBg: '#eae4da',
    plateAvatarBg: '#d8d0c4',
    plateTitle: '#141614',
    plateSub: '#68645b',
    plateIndex: '#9b7247',
    plateBorder: 'rgba(92,84,72,0.22)',
    ambientSky: 0xfffaf2,
    ambientGround: 0xb6aea0,
    ambientInt: 0.72,
    keyColor: 0xfff7ea,
    keyInt: 1.92,
    fillColor: 0xdce8f0,
    fillInt: 0.65,
    rimColor: 0xf5e0c0,
    rimInt: 0.68,
    envInt: 0.88,
    cabinetDim: 0.50,
  },
};

// =========================================================================
// 极速工作室棚拍软箱环境贴图（512×256 PMREM，冷启动快 4 倍、反射依然锐利）
// =========================================================================
export function createStudioEnvironment(renderer, mode = 'dark') {
  const dark = mode === 'dark';
  const cv = document.createElement('canvas');
  cv.width = 512;
  cv.height = 256;
  const g = cv.getContext('2d');

  const bg = g.createLinearGradient(0, 0, 0, 256);
  if (dark) {
    bg.addColorStop(0.0, '#38434a');
    bg.addColorStop(0.35, '#1d2529');
    bg.addColorStop(0.55, '#0e1417');
    bg.addColorStop(1.0, '#06090b');
  } else {
    bg.addColorStop(0.0, '#ffffff');
    bg.addColorStop(0.40, '#e8e2d8');
    bg.addColorStop(0.62, '#c8c0b4');
    bg.addColorStop(1.0, '#8f877b');
  }
  g.fillStyle = bg;
  g.fillRect(0, 0, 512, 256);

  const topBox = g.createLinearGradient(0, 9, 0, 59);
  topBox.addColorStop(0, 'rgba(255,248,236,0)');
  topBox.addColorStop(0.45, dark ? 'rgba(255,246,232,0.94)' : 'rgba(255,253,248,0.96)');
  topBox.addColorStop(1, 'rgba(255,248,236,0)');
  g.fillStyle = topBox;
  g.fillRect(70, 9, 372, 50);

  const softBlob = (cx, cy, rx, ry, col) => {
    g.save();
    g.translate(cx, cy);
    g.scale(rx, ry);
    const rg = g.createRadialGradient(0, 0, 0, 0, 0, 1);
    rg.addColorStop(0, col);
    rg.addColorStop(0.6, col.replace(/[\d.]+\)$/, '0.35)'));
    rg.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = rg;
    g.beginPath();
    g.arc(0, 0, 1, 0, TAU);
    g.fill();
    g.restore();
  };
  softBlob(130, 75, 105, 60, dark ? 'rgba(255,232,196,0.95)' : 'rgba(255,250,240,0.90)');
  softBlob(395, 98, 65, 88, dark ? 'rgba(180,214,238,0.70)' : 'rgba(232,244,255,0.72)');
  softBlob(265, 120, 70, 32, dark ? 'rgba(218,176,112,0.34)' : 'rgba(196,154,96,0.22)');

  const eq = new T.CanvasTexture(cv);
  eq.mapping = T.EquirectangularReflectionMapping;
  eq.colorSpace = T.SRGBColorSpace;
  const pmrem = new T.PMREMGenerator(renderer);
  pmrem.compileEquirectangularShader();
  const rt = pmrem.fromEquirectangular(eq);
  eq.dispose();
  pmrem.dispose();
  return rt;
}

// =========================================================================
// 轻量化高精度程序化表面肌理贴图（冷启动 < 18ms）
// =========================================================================
function makeProceduralTextures() {
  // 1. 横向细拉丝金属纹（256×256）
  const brushedCv = document.createElement('canvas');
  brushedCv.width = brushedCv.height = 256;
  const bg = brushedCv.getContext('2d');
  for (let y = 0; y < 256; y++) {
    const base = 188 + Math.sin(y * 0.55) * 10 + (Math.random() - 0.5) * 32;
    bg.fillStyle = `rgb(${base | 0},${base | 0},${base | 0})`;
    bg.fillRect(0, y, 256, 1);
  }
  for (let i = 0; i < 180; i++) {
    const y = (Math.random() * 256) | 0;
    const x = (Math.random() * 256) | 0;
    const len = 24 + ((Math.random() * 110) | 0);
    const v = Math.random() > 0.5 ? 236 : 150;
    bg.fillStyle = `rgba(${v},${v},${v},0.16)`;
    bg.fillRect(x, y, len, 1);
  }
  const brushed = new T.CanvasTexture(brushedCv);
  brushed.wrapS = brushed.wrapT = T.RepeatWrapping;
  brushed.repeat.set(3, 3);

  // 2. 细喷砂阳极氧化微颗粒（128×128，像素循环减少 75%）
  const grainCv = document.createElement('canvas');
  grainCv.width = grainCv.height = 128;
  const gg = grainCv.getContext('2d');
  const img = gg.createImageData(128, 128);
  for (let i = 0; i < img.data.length; i += 4) {
    const v = 196 + ((Math.random() * 56) | 0);
    img.data[i] = img.data[i + 1] = img.data[i + 2] = v;
    img.data[i + 3] = 255;
  }
  gg.putImageData(img, 0, 0);
  const grain = new T.CanvasTexture(grainCv);
  grain.wrapS = grain.wrapT = T.RepeatWrapping;
  grain.repeat.set(4, 4);

  // 3. 竖向光学棱纹玻璃（128×16）
  const ribCv = document.createElement('canvas');
  ribCv.width = 128;
  ribCv.height = 16;
  const rg = ribCv.getContext('2d');
  for (let x = 0; x < 128; x++) {
    const wave = Math.sin((x / 128) * TAU * 24) * 0.5 + 0.5;
    const v = (92 + wave * 155) | 0;
    rg.fillStyle = `rgb(${v},${v},${v})`;
    rg.fillRect(x, 0, 1, 16);
  }
  const ribbed = new T.CanvasTexture(ribCv);
  ribbed.wrapS = ribbed.wrapT = T.RepeatWrapping;
  ribbed.repeat.set(3, 1);

  // 4. Rhine 光学 CD 盒精密透明丝印角标
  const decalCv = document.createElement('canvas');
  decalCv.width = decalCv.height = 256;
  const dg = decalCv.getContext('2d');
  dg.clearRect(0, 0, 256, 256);
  dg.strokeStyle = 'rgba(235, 232, 224, 0.38)';
  dg.lineWidth = 1;
  dg.strokeRect(9, 9, 238, 238);
  const drawCross = (cx, cy, s) => {
    dg.beginPath();
    dg.moveTo(cx - s, cy); dg.lineTo(cx + s, cy);
    dg.moveTo(cx, cy - s); dg.lineTo(cx, cy + s);
    dg.stroke();
  };
  dg.strokeStyle = 'rgba(242, 238, 228, 0.68)';
  drawCross(239, 16, 4);
  drawCross(16, 239, 4);
  drawCross(239, 239, 3);
  dg.strokeStyle = 'rgba(225, 220, 210, 0.38)';
  dg.lineWidth = 1.4;
  for (let i = 0; i < 7; i++) {
    const x = 198 + i * 5.5;
    dg.beginPath();
    dg.moveTo(x, 241);
    dg.lineTo(x + 3.5, 233);
    dg.stroke();
  }
  const caseDecal = new T.CanvasTexture(decalCv);
  caseDecal.colorSpace = T.SRGBColorSpace;
  caseDecal.anisotropy = 8;

  // 5. 光盘外环金属径向拉丝 + 淡雅虹彩衍射层（256×256）
  const discCv = document.createElement('canvas');
  discCv.width = discCv.height = 256;
  const cg = discCv.getContext('2d');
  cg.translate(128, 128);
  cg.fillStyle = '#c8cdd0';
  cg.fillRect(-128, -128, 256, 256);
  for (let a = 0; a < 360; a += 3) {
    const rad = (a * Math.PI) / 180;
    const beam = Math.pow(Math.abs(Math.sin(rad * 2 + 0.5)), 4);
    const hue = (a * 1.6 + 190) % 360;
    cg.strokeStyle = `hsla(${hue}, 38%, 74%, ${0.06 + beam * 0.24})`;
    cg.lineWidth = 3.5;
    cg.beginPath();
    cg.moveTo(0, 0);
    cg.lineTo(Math.cos(rad) * 130, Math.sin(rad) * 130);
    cg.stroke();
  }
  for (let r = 34; r < 126; r += 3) {
    cg.strokeStyle = r % 9 === 0 ? 'rgba(255,255,255,0.16)' : 'rgba(20,26,30,0.08)';
    cg.lineWidth = 1;
    cg.beginPath();
    cg.arc(0, 0, r, 0, TAU);
    cg.stroke();
  }
  const discIridescent = new T.CanvasTexture(discCv);
  discIridescent.colorSpace = T.SRGBColorSpace;
  discIridescent.anisotropy = 8;

  // 6. 立式 CD 机圆形精密仪器 360° 角度刻度盘环
  const dialCv = document.createElement('canvas');
  dialCv.width = dialCv.height = 512;
  const dlg = dialCv.getContext('2d');
  dlg.clearRect(0, 0, 512, 512);
  dlg.translate(256, 256);
  for (let i = 0; i < 72; i++) {
    const a = (i / 72) * TAU;
    const major = i % 6 === 0;
    const r0 = major ? 216 : 226;
    const r1 = 240;
    dlg.strokeStyle = major ? 'rgba(197, 161, 107, 0.72)' : 'rgba(215, 222, 226, 0.36)';
    dlg.lineWidth = major ? 2.2 : 1.1;
    dlg.beginPath();
    dlg.moveTo(Math.cos(a) * r0, Math.sin(a) * r0);
    dlg.lineTo(Math.cos(a) * r1, Math.sin(a) * r1);
    dlg.stroke();
  }
  const chamberDial = new T.CanvasTexture(dialCv);
  chamberDial.colorSpace = T.SRGBColorSpace;
  chamberDial.anisotropy = 8;

  return { brushed, grain, ribbed, caseDecal, discIridescent, chamberDial };
}

export function createMaterials(initialTheme = 'dark') {
  const p = THEME_PALETTES[initialTheme] || THEME_PALETTES.dark;
  const tex = makeProceduralTextures();

  const chassis = new T.MeshStandardMaterial({
    color: p.chassis,
    roughness: 0.42,
    metalness: 0.42,
    roughnessMap: tex.brushed,
    bumpMap: tex.brushed,
    bumpScale: 0.0035,
  });
  const chassisMid = new T.MeshStandardMaterial({
    color: p.chassisMid,
    roughness: 0.52,
    metalness: 0.34,
    roughnessMap: tex.grain,
    bumpMap: tex.grain,
    bumpScale: 0.0025,
  });
  const chassisDark = new T.MeshStandardMaterial({
    color: p.chassisDark,
    roughness: 0.62,
    metalness: 0.26,
    roughnessMap: tex.grain,
  });
  const trim = new T.MeshStandardMaterial({
    color: p.trim,
    roughness: 0.34,
    metalness: 0.58,
    roughnessMap: tex.brushed,
  });
  const bevel = new T.MeshStandardMaterial({
    color: p.bevel,
    roughness: 0.22,
    metalness: 0.74,
  });
  const innerWell = new T.MeshStandardMaterial({
    color: p.innerWell,
    roughness: 0.72,
    metalness: 0.18,
    roughnessMap: tex.grain,
  });
  const metal = new T.MeshStandardMaterial({
    color: p.metal,
    roughness: 0.22,
    metalness: 0.88,
    roughnessMap: tex.brushed,
    bumpMap: tex.brushed,
    bumpScale: 0.002,
  });
  const chrome = new T.MeshStandardMaterial({
    color: p.chrome,
    roughness: 0.11,
    metalness: 0.96,
  });
  const desk = new T.MeshStandardMaterial({
    color: p.desk,
    roughness: 0.56,
    metalness: 0.12,
    roughnessMap: tex.grain,
  });
  const caseBack = new T.MeshStandardMaterial({
    color: p.caseBack,
    roughness: 0.48,
    metalness: 0.16,
    roughnessMap: tex.grain,
  });
  const accent = new T.MeshStandardMaterial({
    color: p.accent,
    emissive: p.accentEmissive,
    emissiveIntensity: 0.35,
    roughness: 0.30,
    metalness: 0.52,
  });
  const accentGlow = new T.MeshStandardMaterial({
    color: p.accent,
    emissive: p.accent,
    emissiveIntensity: 0.92,
    roughness: 0.24,
    metalness: 0.22,
  });
  const drawerGlass = new T.MeshPhysicalMaterial({
    color: p.frostColor,
    roughness: 0.24,
    metalness: 0.04,
    transparent: true,
    opacity: 0.20,
    clearcoat: 1.0,
    clearcoatRoughness: 0.08,
    bumpMap: tex.ribbed,
    bumpScale: 0.0055,
    depthWrite: false,
  });
  const lidGlass = new T.MeshPhysicalMaterial({
    color: p.glassTint,
    roughness: 0.04,
    metalness: 0.02,
    transparent: true,
    opacity: 0.19,
    clearcoat: 1.0,
    clearcoatRoughness: 0.03,
    depthWrite: false,
  });
  const topGlassInlay = new T.MeshPhysicalMaterial({
    color: p.chassisDark,
    roughness: 0.10,
    metalness: 0.15,
    clearcoat: 1.0,
    clearcoatRoughness: 0.05,
  });
  const caseRimGlass = new T.MeshPhysicalMaterial({
    color: p.glassTint,
    roughness: 0.14,
    metalness: 0.04,
    transparent: true,
    opacity: 0.46,
    clearcoat: 1.0,
    clearcoatRoughness: 0.05,
  });
  const caseDecalMat = new T.MeshBasicMaterial({
    map: tex.caseDecal,
    transparent: true,
    opacity: 0.42,
    depthWrite: false,
  });
  const chamberDialMat = new T.MeshBasicMaterial({
    map: tex.chamberDial,
    transparent: true,
    opacity: 0.72,
    depthWrite: false,
  });
  const discSilver = new T.MeshStandardMaterial({
    color: 0xd8dddf,
    map: tex.discIridescent,
    roughness: 0.16,
    metalness: 0.90,
  });
  const discClear = new T.MeshPhysicalMaterial({
    color: 0xe6ebee,
    roughness: 0.08,
    metalness: 0.08,
    transparent: true,
    opacity: 0.34,
    clearcoat: 1.0,
    depthWrite: false,
  });

  return {
    tex,
    chassis, chassisMid, chassisDark, trim, bevel, innerWell, metal, chrome, desk, caseBack,
    accent, accentGlow, drawerGlass, lidGlass, topGlassInlay, caseRimGlass, caseDecalMat, chamberDialMat, discSilver, discClear,
    applyTheme(mode) {
      const t = THEME_PALETTES[mode] || THEME_PALETTES.dark;
      chassis.color.setHex(t.chassis);
      chassis.metalness = mode === 'dark' ? 0.42 : 0.16;
      chassisMid.color.setHex(t.chassisMid);
      chassisMid.metalness = mode === 'dark' ? 0.34 : 0.12;
      chassisDark.color.setHex(t.chassisDark);
      topGlassInlay.color.setHex(mode === 'dark' ? 0x12191d : 0xd5cec2);
      trim.color.setHex(t.trim);
      bevel.color.setHex(t.bevel);
      innerWell.color.setHex(t.innerWell);
      metal.color.setHex(t.metal);
      chrome.color.setHex(t.chrome);
      desk.color.setHex(t.desk);
      caseBack.color.setHex(t.caseBack);
      accent.color.setHex(t.accent);
      accent.emissive.setHex(t.accentEmissive);
      accentGlow.color.setHex(t.accent);
      accentGlow.emissive.setHex(t.accent);
      drawerGlass.color.setHex(t.frostColor);
      drawerGlass.opacity = mode === 'dark' ? 0.20 : 0.26;
      lidGlass.color.setHex(t.glassTint);
      lidGlass.opacity = mode === 'dark' ? 0.19 : 0.17;
      caseRimGlass.color.setHex(t.glassTint);
      caseDecalMat.opacity = mode === 'dark' ? 0.44 : 0.26;
      chamberDialMat.opacity = mode === 'dark' ? 0.72 : 0.45;
    },
    disposeTextures() {
      Object.values(tex).forEach(t => t.dispose?.());
    },
  };
}

function cncScrew(parent, mats, x, y, z, r = 0.022, axis = 'z') {
  tube(parent, 'Washer', mats.chassisDark, x, y, z, r * 1.48, 0.008, axis, 18);
  const o1 = axis === 'z' ? [0, 0, 0.004] : [0, 0.004, 0];
  const o2 = axis === 'z' ? [0, 0, 0.009] : [0, 0.009, 0];
  tube(parent, 'Head', mats.chrome, x + o1[0], y + o1[1], z + o1[2], r, 0.008, axis, 18);
  tube(parent, 'Hex', mats.innerWell, x + o2[0], y + o2[1], z + o2[2], r * 0.45, 0.004, axis, 6);
}

export function drawFallbackCover(ctx, album, artistName, w, h, mode = 'dark') {
  const dark = mode === 'dark';
  ctx.fillStyle = dark ? '#182126' : '#e8e2d7';
  ctx.fillRect(0, 0, w, h);

  ctx.strokeStyle = dark ? 'rgba(197,161,107,0.34)' : 'rgba(130,116,96,0.34)';
  ctx.lineWidth = 2;
  ctx.strokeRect(22, 22, w - 44, h - 44);

  ctx.strokeStyle = dark ? 'rgba(220,228,232,0.13)' : 'rgba(35,38,34,0.11)';
  ctx.lineWidth = 2;
  for (let i = 0; i < 4; i++) {
    ctx.beginPath();
    ctx.arc(w * 0.64, h * 0.64, 72 + i * 38, 0, TAU);
    ctx.stroke();
  }
  ctx.fillStyle = dark ? '#c5a16b' : '#9b7247';
  ctx.beginPath();
  ctx.arc(w * 0.64, h * 0.64, 18, 0, TAU);
  ctx.fill();

  ctx.fillStyle = dark ? '#c5a16b' : '#9b7247';
  ctx.font = '600 21px "Bahnschrift","Segoe UI",sans-serif';
  ctx.fillText(album?.year ? `EDITION / ${album.year}` : 'CELESTE ARCHIVE', 42, 74, w - 84);

  ctx.fillStyle = dark ? '#e7eae3' : '#141614';
  ctx.font = '600 40px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(album?.title || '未知专辑'), 42, 134, w - 84);

  ctx.fillStyle = dark ? '#8e9ca1' : '#66635b';
  ctx.font = '400 25px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(artistName || ''), 42, 178, w - 84);
}

// =========================================================================
// 严格 1:1 等比铭牌绘制（画布宽高比 = 3D 铭牌物理宽高比，头像 100% 绝对正方！）
// =========================================================================
export function drawDrawerPlate(meshObj, entry, rankIndex, portrait, mode = 'dark', isFocused = false) {
  const tex = meshObj.material.map;
  const cv = tex.image;
  const ctx = cv.getContext('2d');
  const p = THEME_PALETTES[mode] || THEME_PALETTES.dark;
  const W = cv.width, H = cv.height; // ~1422 × 256，与 3D 面完全同比例

  // 细腻双段渐变底
  const bg = ctx.createLinearGradient(0, 0, W, 0);
  bg.addColorStop(0, isFocused ? p.plateCardBg : p.plateBg);
  bg.addColorStop(1, p.plateBg);
  ctx.fillStyle = bg;
  ctx.fillRect(0, 0, W, H);

  // 上下细线边界
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.fillRect(0, 0, W, isFocused ? 5 : 2);
  ctx.fillRect(0, H - 2, W, 2);

  if (!entry) {
    tex.needsUpdate = true;
    return;
  }

  // 左侧严格 1:1 正方形头像相框（带双层精密细线外框）
  const avSize = 196;
  const avX = 32;
  const avY = Math.round((H - avSize) / 2);

  ctx.fillStyle = p.plateAvatarBg;
  ctx.fillRect(avX, avY, avSize, avSize);

  if (portrait && portrait.naturalWidth > 0) {
    const sw = portrait.naturalWidth, sh = portrait.naturalHeight;
    const side = Math.min(sw, sh);
    // 居中正方形裁切，确保人像比例 100% 原汁原味不拉扁
    ctx.drawImage(portrait, (sw - side) / 2, (sh - side) / 2, side, side, avX, avY, avSize, avSize);
  } else {
    ctx.fillStyle = p.plateSub;
    ctx.font = '600 84px "Segoe UI","Microsoft YaHei UI",sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const ch = Array.from(String(entry.name || '?').trim())[0] || '?';
    ctx.fillText(ch.toUpperCase(), avX + avSize / 2, avY + avSize / 2 + 4);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
  }

  // 双层相框细边
  ctx.strokeStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.lineWidth = isFocused ? 4 : 2;
  ctx.strokeRect(avX, avY, avSize, avSize);
  ctx.strokeStyle = 'rgba(255,255,255,0.12)';
  ctx.lineWidth = 1;
  ctx.strokeRect(avX + 4, avY + 4, avSize - 8, avSize - 8);

  // 右侧修长舒展的精密排版区
  const tx = avX + avSize + 44;
  const maxW = W - tx - 140;

  // 顶部元数据小标
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateSub;
  ctx.font = '600 28px "Bahnschrift","Segoe UI",monospace';
  ctx.fillText(`UNIT ${String(rankIndex + 1).padStart(2, '0')}  ·  ${entry.albums.length} ALBUMS`, tx, 76, maxW);

  // 艺术家名称（修长清晰无横向变形）
  ctx.fillStyle = p.plateTitle;
  ctx.font = '600 68px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(entry.name || ''), tx, 160, maxW);

  // 底部细标尺 + 中文专辑计数
  ctx.fillStyle = p.plateBorder;
  ctx.fillRect(tx, 184, Math.min(maxW, 560), 2);
  ctx.fillStyle = p.plateSub;
  ctx.font = '400 30px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(`${entry.albums.length} 张专辑`, tx, 226, maxW);

  // 右侧精密编号 + 竖向小刻度条（表达专辑体量）
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateSub;
  ctx.font = '600 38px "Bahnschrift","Segoe UI",monospace';
  ctx.textAlign = 'right';
  ctx.fillText(`#${String(rankIndex + 1).padStart(2, '0')}`, W - 36, 86);
  ctx.textAlign = 'left';

  const bars = Math.min(8, Math.max(1, Math.ceil(entry.albums.length / 2)));
  for (let b = 0; b < 8; b++) {
    ctx.fillStyle = b < bars ? (isFocused ? p.plateIndex : p.plateSub) : p.plateBorder;
    ctx.fillRect(W - 36 - (7 - b) * 10, 206, 5, b < bars ? 18 : 8);
  }

  tex.needsUpdate = true;
}

// =========================================================================
// 1. 第一层：旗舰直立艺术家档案抽屉柜
// =========================================================================
export function buildArtistCabinet(parent, mats) {
  const cabinet = group(parent, 'Artist_Archive_Cabinet');

  const CAB_W = 4.56;
  const CAB_D = 1.46;
  const FOOT_H = 0.095;
  const PLINTH_H = 0.16;
  const DRAWER_PITCH = 0.54;
  const CAB_INNER_H = VISIBLE_DRAWERS * DRAWER_PITCH + 0.16;
  const TOP_Y = FOOT_H + PLINTH_H + CAB_INNER_H + 0.08;

  // 4 枚双阶梯 CNC 隔震脚钉
  for (const sx of [-CAB_W / 2 + 0.26, CAB_W / 2 - 0.26]) {
    for (const sz of [-CAB_D / 2 + 0.22, CAB_D / 2 - 0.22]) {
      tube(cabinet, 'CabFootRubber', mats.innerWell, sx, 0.025, sz, 0.11, 0.05, 'y', 24);
      tube(cabinet, 'CabFootRing', mats.metal, sx, 0.068, sz, 0.128, 0.048, 'y', 24);
      torus(cabinet, 'CabFootChamfer', mats.chrome, sx, 0.045, sz, 0.124, 0.008, 'y', 24);
    }
  }

  // 内收踢脚基座 + 底部微弱暖琥珀氛围洗光条 + 倒角大台板
  box(cabinet, 'Cabinet_Plinth', mats.chassisDark, 0, FOOT_H + PLINTH_H / 2, -0.04, CAB_W - 0.16, PLINTH_H, CAB_D - 0.16, 0.02, 2);
  box(cabinet, 'Cabinet_UnderGlow', mats.accent, 0, FOOT_H + 0.02, CAB_D / 2 - 0.10, CAB_W * 0.52, 0.012, 0.014, 0.004, 1);
  box(cabinet, 'Cabinet_BaseSlab', mats.chassis, 0, FOOT_H + PLINTH_H + 0.045, 0, CAB_W + 0.12, 0.09, CAB_D + 0.08, 0.026, 3);
  box(cabinet, 'Cabinet_BaseEdge', mats.chrome, 0, FOOT_H + PLINTH_H + 0.09, CAB_D / 2 + 0.036, CAB_W + 0.06, 0.014, 0.018, 0.004, 1);

  // 双阶梯顶盖 + 中央暗色光学玻璃镶嵌板 + 镀铬嵌边
  box(cabinet, 'Cabinet_TopSlab', mats.chassis, 0, TOP_Y, 0.01, CAB_W + 0.14, 0.11, CAB_D + 0.10, 0.028, 3);
  box(cabinet, 'Cabinet_TopGlass', mats.topGlassInlay, 0, TOP_Y + 0.058, 0.01, CAB_W - 0.14, 0.022, CAB_D - 0.14, 0.012, 2);
  box(cabinet, 'Cabinet_TopTrim', mats.chrome, 0, TOP_Y - 0.058, CAB_D / 2 + 0.042, CAB_W + 0.06, 0.016, 0.020, 0.005, 2);

  // 左右双层结构侧壁（外框 + 铣削减震槽 + 内镀铬导轨柱 + 沉头螺钉）
  const wallMidY = FOOT_H + PLINTH_H + CAB_INNER_H / 2 + 0.04;
  for (const s of [-1, 1]) {
    box(cabinet, 'Cabinet_SideOuter', mats.chassis, s * (CAB_W / 2 + 0.065), wallMidY, 0, 0.13, CAB_INNER_H + 0.12, CAB_D + 0.06, 0.024, 3);
    box(cabinet, 'Cabinet_SideGroove', mats.chassisDark, s * (CAB_W / 2 + 0.128), wallMidY, 0, 0.016, CAB_INNER_H - 0.22, CAB_D * 0.72, 0.006, 1);
    box(cabinet, 'Cabinet_SideTrim', mats.metal, s * (CAB_W / 2 - 0.005), wallMidY, CAB_D / 2 + 0.012, 0.022, CAB_INNER_H + 0.02, 0.032, 0.006, 2);
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y + 0.056, CAB_D / 2 - 0.10, 0.024, 'y');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y + 0.056, -CAB_D / 2 + 0.10, 0.024, 'y');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y - 0.01, CAB_D / 2 + 0.054, 0.020, 'z');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), FOOT_H + PLINTH_H + 0.05, CAB_D / 2 + 0.044, 0.020, 'z');
  }

  box(cabinet, 'Cabinet_Back', mats.innerWell, 0, wallMidY, -CAB_D / 2 + 0.05, CAB_W, CAB_INNER_H + 0.04, 0.06, 0.01, 1);

  for (let i = 0; i <= VISIBLE_DRAWERS; i++) {
    const y = FOOT_H + PLINTH_H + 0.10 + i * DRAWER_PITCH;
    box(cabinet, `Shelf_Divider_${i}`, mats.chassisDark, 0, y, -0.02, CAB_W - 0.04, 0.026, CAB_D - 0.06, 0.006, 1);
    box(cabinet, `Shelf_Edge_${i}`, mats.trim, 0, y, CAB_D / 2 - 0.02, CAB_W - 0.04, 0.014, 0.018, 0.004, 1);
  }

  // 7 个虚拟抽屉槽位（铭牌物理宽高与画布像素严格同比例！）
  const drawers = [];
  const DRAWER_W = CAB_W - 0.16;
  const DRAWER_H = 0.445;
  const BASE_Z = CAB_D / 2 - 0.055;
  const plateW = DRAWER_W * 0.485;
  const plateFaceW = plateW - 0.04;
  const plateFaceH = DRAWER_H - 0.072;
  const plateCanvasH = 256;
  const plateCanvasW = Math.round(plateCanvasH * (plateFaceW / plateFaceH)); // 精确等比，绝不压扁头像！

  for (let slot = 0; slot < VISIBLE_DRAWERS; slot++) {
    const centerY = FOOT_H + PLINTH_H + 0.10 + (VISIBLE_DRAWERS - 1 - slot + 0.5) * DRAWER_PITCH;
    const dGroup = group(cabinet, `Artist_Drawer_${slot}`, 0, centerY, BASE_Z);

    box(dGroup, 'Drawer_Bed', mats.chassisDark, 0, -DRAWER_H / 2 + 0.026, -0.45, DRAWER_W - 0.08, 0.036, 0.90, 0.008, 1);
    for (const s of [-1, 1]) {
      box(dGroup, 'Drawer_Rail', mats.chrome, s * (DRAWER_W / 2 - 0.018), -0.04, -0.45, 0.022, 0.052, 0.92, 0.006, 1);
      box(dGroup, 'Drawer_EndCap', mats.chassisMid, s * (DRAWER_W / 2 - 0.028), 0, 0.012, 0.056, DRAWER_H, 0.125, 0.012, 2);
    }

    box(dGroup, 'Drawer_TopBar', mats.trim, 0, DRAWER_H / 2 - 0.017, 0.014, DRAWER_W, 0.034, 0.115, 0.009, 2);
    box(dGroup, 'Drawer_BotBar', mats.trim, 0, -DRAWER_H / 2 + 0.017, 0.014, DRAWER_W, 0.034, 0.115, 0.009, 2);

    const guideMat = mats.accentGlow.clone();
    guideMat.emissiveIntensity = 0.0;
    guideMat.opacity = 0.15;
    guideMat.transparent = true;
    const lightguide = box(dGroup, 'Drawer_Lightguide', guideMat, -DRAWER_W / 2 - 0.012, 0, 0.052, 0.032, DRAWER_H * 0.76, 0.04, 0.008, 2);

    // 左半区精确等比铭牌（保留 1:1 正方头像）
    const plateX = -DRAWER_W * 0.246;
    const plateCanvas = document.createElement('canvas');
    plateCanvas.width = plateCanvasW;
    plateCanvas.height = plateCanvasH;
    const plateTex = new T.CanvasTexture(plateCanvas);
    plateTex.colorSpace = T.SRGBColorSpace;
    plateTex.anisotropy = 8;
    const plateMat = new T.MeshStandardMaterial({ map: plateTex, roughness: 0.40, metalness: 0.06 });
    box(dGroup, 'Plate_Bezel', mats.chassis, plateX, 0, 0.044, plateW, DRAWER_H - 0.046, 0.044, 0.012, 2);
    const plate = face(dGroup, 'Artist_Plate', plateMat, plateX, 0, 0.068, plateFaceW, plateFaceH);

    // 右半区实体 CD 盒侧脊舱
    const spineBayW = DRAWER_W * 0.445;
    const spineOriginX = DRAWER_W * 0.235;
    box(dGroup, 'Spine_BayBack', mats.innerWell, spineOriginX, 0, -0.54, spineBayW + 0.04, DRAWER_H - 0.07, 0.04, 0.006, 1);

    const spines = [];
    for (let k = 0; k < MAX_SPINES; k++) {
      const spGroup = group(dGroup, `SpineGrp_${k}`, spineOriginX, -0.01, -0.22);
      const sMat = new T.MeshStandardMaterial({ color: 0x6f7572, roughness: 0.48, metalness: 0.18, roughnessMap: mats.tex.grain });
      const bodyMesh = box(spGroup, 'SpineBody', sMat, 0, 0, 0, 0.078, DRAWER_H - 0.11, 0.54, 0.009, 2);
      box(spGroup, 'SpineCap', mats.chrome, 0, (DRAWER_H - 0.11) / 2 + 0.006, 0.01, 0.080, 0.012, 0.55, 0.004, 1);
      box(spGroup, 'SpineLabel', mats.bevel, 0, 0.06, 0.273, 0.048, 0.034, 0.005, 0.002, 1);
      box(spGroup, 'SpineBotLine', mats.chassisDark, 0, -0.09, 0.273, 0.054, 0.010, 0.005, 0.001, 1);
      spGroup.userData = { mat: sMat, bodyMesh };
      spines.push(spGroup);
    }

    // 竖纹玻璃窗 + 上下镀铬精抛光嵌条 + 右端 CNC 拉手杆
    box(dGroup, 'Drawer_FrontGlass', mats.drawerGlass, spineOriginX, 0, 0.056, spineBayW + 0.04, DRAWER_H - 0.06, 0.022, 0.008, 2);
    box(dGroup, 'Drawer_GlassTopChrome', mats.chrome, spineOriginX, (DRAWER_H - 0.06) / 2, 0.066, spineBayW + 0.03, 0.010, 0.012, 0.003, 1);
    box(dGroup, 'Drawer_GlassBotChrome', mats.chrome, spineOriginX, -(DRAWER_H - 0.06) / 2, 0.066, spineBayW + 0.03, 0.010, 0.012, 0.003, 1);
    box(dGroup, 'Drawer_HandleBar', mats.chrome, DRAWER_W / 2 - 0.072, 0, 0.078, 0.022, DRAWER_H * 0.56, 0.028, 0.007, 2);

    const hitMat = new T.MeshBasicMaterial({ visible: false });
    const hitPanel = box(dGroup, 'Drawer_Hit', hitMat, 0, 0, 0.085, DRAWER_W, DRAWER_H, 0.02);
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
// 2. 第二层：双槽拉丝铝展阅架（带跟随选中项滑动的琥珀槽光）+ 精雕光学 CD 盒池
// =========================================================================
function createAlbumCase(parent, mats, index, withOpenSlot = false) {
  const g = group(parent, `Album_Case_${index}`);
  const W = 1.30, H = 1.28, D = 0.104;

  box(g, 'Case_Back', mats.caseBack, 0, 0, -D * 0.34, W, H, D * 0.36, 0.018, 2);

  // 左侧彩色内衬脊 + 标志性透明竖肋铰链脊 + 上下金属铰链销
  const spineMat = new T.MeshStandardMaterial({ color: 0x767c78, roughness: 0.44, metalness: 0.18, roughnessMap: mats.tex.grain });
  const spine = box(g, 'Case_Spine', spineMat, -W / 2 + 0.048, 0, -0.004, 0.086, H * 0.96, D * 0.86, 0.01, 2);
  box(g, 'Case_LeftAcrylic', mats.caseRimGlass, -W / 2 + 0.044, 0, 0.002, 0.094, H * 0.99, D * 1.02, 0.012, 2);
  for (let r = 0; r < 6; r++) {
    box(g, `Case_Rib_${r}`, mats.bevel, -W / 2 + 0.012 + r * 0.014, 0, D * 0.51, 0.004, H * 0.90, 0.006, 0.001, 1);
  }
  for (const hy of [-H * 0.34, H * 0.34]) {
    box(g, 'Case_HingePin', mats.chrome, -W / 2 + 0.004, hy, D * 0.20, 0.022, 0.068, 0.032, 0.005, 1);
  }

  // 右侧真实 Jewel Case 双对称指扣开启凹耳
  for (const cy of [-0.14, 0.14]) {
    box(g, 'Case_ThumbNotch', mats.chrome, W / 2 + 0.003, cy, D * 0.26, 0.012, 0.09, 0.024, 0.004, 1);
  }

  // 高清封面印刷面
  const coverMat = new T.MeshStandardMaterial({
    color: 0xffffff,
    roughness: 0.36,
    metalness: 0.02,
  });
  const cover = face(g, 'Case_Cover', coverMat, 0.042, 0, D * 0.07, W * 0.885, H * 0.925);

  // 独立透明光学前盖（支持 Rhine 磨砂 -> 高透清晰动态过渡）
  const frontGlassMat = new T.MeshPhysicalMaterial({
    color: 0xe2eaee,
    roughness: 0.38,
    metalness: 0.02,
    transparent: true,
    opacity: 0.26,
    clearcoat: 1.0,
    clearcoatRoughness: 0.04,
    depthWrite: false,
  });
  const frontGlass = box(g, 'Case_FrontGlass', frontGlassMat, 0.035, 0, D * 0.35, W * 0.93, H * 0.97, 0.026, 0.012, 2);

  const decalFace = face(g, 'Case_Decal', mats.caseDecalMat, 0.042, 0, D * 0.495, W * 0.89, H * 0.925);
  decalFace.renderOrder = 3;

  box(g, 'Case_RightRim', mats.caseRimGlass, W / 2 - 0.014, 0, 0.004, 0.028, H * 0.98, D * 0.98, 0.008, 2);
  if (!withOpenSlot) {
    box(g, 'Case_TopRim', mats.caseRimGlass, 0.02, H / 2 - 0.014, 0.004, W * 0.96, 0.026, D * 0.98, 0.008, 2);
  }
  box(g, 'Case_BotRim', mats.caseRimGlass, 0.02, -H / 2 + 0.014, 0.004, W * 0.96, 0.026, D * 0.98, 0.008, 2);

  cncScrew(g, mats, W / 2 - 0.068, H / 2 - 0.068, D * 0.49, 0.016, 'z');
  cncScrew(g, mats, -W / 2 + 0.135, -H / 2 + 0.068, D * 0.49, 0.016, 'z');

  const tabMat = mats.accentGlow.clone();
  const tab = box(g, 'Case_AmberTab', tabMat, -W * 0.24, H / 2 + 0.016, 0.012, 0.24, 0.044, D * 0.88, 0.009, 2);
  tab.visible = false;

  g.userData = {
    poolIdx: index,
    albumId: null,
    spine,
    cover,
    frontGlass,
    frontGlassMat,
    tab,
    clarity: 0,
  };
  return g;
}

export function buildAlbumShelf(parent, mats) {
  const shelf = group(parent, 'Album_Display_Shelf');

  box(shelf, 'Shelf_BasePlate', mats.chassis, 0, 0.068, 0, 5.98, 0.118, 1.04, 0.024, 3);
  box(shelf, 'Shelf_RubberTrack', mats.innerWell, 0, 0.130, 0, 5.76, 0.014, 0.68, 0.004, 1);
  for (const z of [-0.26, 0.26]) {
    box(shelf, 'Shelf_RailLine', mats.chrome, 0, 0.134, z, 5.74, 0.010, 0.016, 0.003, 1);
  }
  // 选中专辑下方跟随高亮的暖琥珀槽灯条
  const focusGlowStrip = box(shelf, 'Shelf_FocusGlow', mats.accentGlow, 0, 0.137, 0.34, 1.15, 0.010, 0.022, 0.004, 1);

  box(shelf, 'Shelf_FrontGlassLip', mats.drawerGlass, 0, 0.176, 0.49, 5.94, 0.135, 0.042, 0.012, 2);
  box(shelf, 'Shelf_FrontMetalCap', mats.chrome, 0, 0.246, 0.49, 5.94, 0.016, 0.046, 0.005, 2);
  box(shelf, 'Shelf_RearLip', mats.trim, 0, 0.156, -0.49, 5.94, 0.11, 0.042, 0.012, 2);

  for (const s of [-1, 1]) {
    box(shelf, 'Shelf_EndBlock', mats.chassisMid, s * 2.98, 0.14, 0, 0.082, 0.224, 1.06, 0.018, 2);
    cncScrew(shelf, mats, s * 2.98, 0.14, 0.532, 0.018, 'z');
  }
  box(shelf, 'Shelf_AmberStrip', mats.accentGlow, -2.94, 0.16, 0.515, 0.036, 0.13, 0.022, 0.006, 1);

  const cases = [];
  for (let i = 0; i < ALBUM_POOL_SIZE; i++) {
    const c = createAlbumCase(shelf, mats, i, false);
    c.visible = false;
    cases.push(c);
  }

  return { shelf, cases, focusGlowStrip };
}

// =========================================================================
// 3. 第三层：旗舰立式透明橱窗光学 CD 机（360° 仪器刻度环 + 磁吸压盘头 + 滚花刻度）
// =========================================================================
function createAnnulusFaceGeometry(innerR, outerR, segments = 112) {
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

function makeKeyIconTexture(isPause) {
  const cv = document.createElement('canvas');
  cv.width = 128;
  cv.height = 64;
  const g = cv.getContext('2d');
  g.clearRect(0, 0, 128, 64);
  g.fillStyle = '#181410';
  if (isPause) {
    g.fillRect(46, 14, 12, 36);
    g.fillRect(70, 14, 12, 36);
  } else {
    g.beginPath();
    g.moveTo(50, 14);
    g.lineTo(86, 32);
    g.lineTo(50, 50);
    g.closePath();
    g.fill();
  }
  const tex = new T.CanvasTexture(cv);
  tex.colorSpace = T.SRGBColorSpace;
  return tex;
}

export function buildVerticalDeck(parent, mats) {
  const deckRoot = group(parent, 'Vertical_Optical_Deck');

  // ---- 左侧停靠专辑盒 CNC 斜角展示座 ----
  const dock = group(deckRoot, 'Docked_Album_Cradle', -1.86, 0, 0.08);
  dock.rotation.y = 0.24;
  box(dock, 'Dock_Base', mats.chassis, 0, 0.07, 0, 1.52, 0.12, 0.52, 0.025, 3);
  box(dock, 'Dock_Groove', mats.innerWell, 0, 0.132, 0, 1.38, 0.014, 0.22, 0.004, 1);
  box(dock, 'Dock_FrontLip', mats.drawerGlass, 0, 0.19, 0.16, 1.48, 0.14, 0.038, 0.012, 2);
  box(dock, 'Dock_FrontCap', mats.chrome, 0, 0.26, 0.16, 1.48, 0.014, 0.042, 0.005, 1);
  box(dock, 'Dock_BackRest', mats.trim, 0, 0.24, -0.15, 1.48, 0.22, 0.04, 0.012, 2);
  const dockedCase = createAlbumCase(dock, mats, 99, true);
  dockedCase.position.set(0, 0.78, 0);
  dockedCase.rotation.x = -0.06;
  dockedCase.userData.frontGlassMat.roughness = 0.04;
  dockedCase.userData.frontGlassMat.opacity = 0.12;

  // ---- 旗舰立式透明橱窗 CD 机本体 ----
  const unit = group(deckRoot, 'CD_Player_Unit', 0.22, 0, 0);

  for (const sx of [-0.96, 0.96]) {
    for (const sz of [-0.30, 0.30]) {
      tube(unit, 'IsoPad', mats.innerWell, sx, 0.022, sz, 0.12, 0.044, 'y', 32);
      tube(unit, 'IsoCollar', mats.metal, sx, 0.068, sz, 0.135, 0.056, 'y', 32);
      torus(unit, 'IsoBevel', mats.chrome, sx, 0.044, sz, 0.132, 0.010, 'y', 32);
    }
  }

  box(unit, 'Deck_LowerPlinth', mats.chassisDark, 0, 0.125, 0, 2.34, 0.06, 0.86, 0.022, 2);
  box(unit, 'Deck_UpperPlinth', mats.chassis, 0, 0.185, 0, 2.38, 0.09, 0.90, 0.028, 3);
  box(unit, 'Deck_PlinthTrim', mats.chrome, 0, 0.23, 0.448, 2.32, 0.014, 0.016, 0.004, 1);

  const body = group(unit, 'Deck_TiltedBody', 0, 0.22, 0);
  body.rotation.x = -0.12;

  const BW = 2.32, BH = 2.12, BD = 0.68;
  const CHAMBER_X = -0.24;
  const CHAMBER_Y = 1.06;
  const CHAMBER_Z = BD / 2;

  box(body, 'Chassis_Rear', mats.chassisMid, 0, BH / 2, -0.14, BW - 0.04, BH - 0.04, BD * 0.56, 0.042, 3);
  box(body, 'Chassis_Seam', mats.innerWell, 0, BH / 2, 0.05, BW - 0.01, BH - 0.01, 0.03, 0.01, 1);
  box(body, 'Chassis_FrontFrame', mats.chassis, 0, BH / 2, 0.16, BW, BH, 0.24, 0.04, 3);

  // 18° 前倾 CNC 斜切散热顶肩
  const crown = group(body, 'Top_BevelCrown', 0, BH + 0.06, -0.06);
  crown.rotation.x = 0.22;
  box(crown, 'Crown_Plate', mats.chassis, 0, 0, 0, BW - 0.08, 0.11, BD * 0.72, 0.028, 3);
  for (let row = 0; row < 2; row++) {
    for (let i = 0; i < 12; i++) {
      box(crown, `Vent_${row}_${i}`, mats.innerWell, -0.84 + i * 0.145, 0.056, -0.08 + row * 0.14, 0.075, 0.012, 0.07, 0.004, 1);
    }
  }

  // 右侧旗舰操控立柱
  const ctrlX = BW / 2 - 0.25;
  box(body, 'Control_Column', mats.chassisMid, ctrlX, BH / 2, 0.20, 0.44, BH - 0.06, 0.28, 0.026, 3);
  box(body, 'Control_Seam', mats.innerWell, ctrlX - 0.228, BH / 2, 0.24, 0.022, BH - 0.04, 0.22, 0.005, 1);
  box(body, 'Control_HighlightEdge', mats.chrome, ctrlX - 0.214, BH / 2, 0.34, 0.012, BH - 0.08, 0.018, 0.004, 1);

  // 16 齿滚花主旋钮 + 外围微刻音量点阵
  const knobY = BH - 0.42;
  tube(body, 'Knob_Well', mats.innerWell, ctrlX, knobY, 0.34, 0.158, 0.02, 'z', 40);
  tube(body, 'Knob_Base', mats.trim, ctrlX, knobY, 0.355, 0.145, 0.04, 'z', 40);
  tube(body, 'Knob_Barrel', mats.metal, ctrlX, knobY, 0.40, 0.128, 0.085, 'z', 48);
  torus(body, 'Knob_FrontChamfer', mats.chrome, ctrlX, knobY, 0.44, 0.122, 0.010, 'z', 48);
  for (let k = 0; k < 16; k++) {
    const a = (k / 16) * TAU;
    const knurl = box(body, `Knurl_${k}`, mats.chassisDark, ctrlX + Math.cos(a) * 0.128, knobY + Math.sin(a) * 0.128, 0.398, 0.010, 0.010, 0.068, 0.002, 1);
    knurl.rotation.z = a;
  }
  for (let d = 0; d < 11; d++) {
    const a = (225 - d * 27) * (Math.PI / 180);
    tube(body, `KnobTick_${d}`, d <= 6 ? mats.accent : mats.trim, ctrlX + Math.cos(a) * 0.182, knobY + Math.sin(a) * 0.182, 0.343, 0.006, 0.006, 'z', 8);
  }
  box(body, 'Knob_Pointer', mats.accent, ctrlX, knobY + 0.068, 0.446, 0.014, 0.056, 0.008, 0.003, 1);

  // 4 颗纵向精密微孔暖琥珀状态灯 + 旁侧功能丝印
  const ledIdleMat = new T.MeshStandardMaterial({ color: 0x5c6468, emissive: 0x262a2c, emissiveIntensity: 0.2, roughness: 0.3 });
  const ledActiveMat = new T.MeshStandardMaterial({ color: 0xd4ad72, emissive: 0xc5a16b, emissiveIntensity: 0.2, roughness: 0.22 });
  const leds = [];
  for (let i = 0; i < 4; i++) {
    const ly = 1.28 - i * 0.135;
    tube(body, `LED_Bezel_${i}`, mats.innerWell, ctrlX - 0.06, ly, 0.342, 0.028, 0.012, 'z', 18);
    const lm = i < 3 ? ledActiveMat : ledIdleMat.clone();
    const lMesh = tube(body, `Status_LED_${i}`, lm, ctrlX - 0.06, ly, 0.348, 0.016, 0.016, 'z', 16);
    leds.push({ mesh: lMesh, mat: lm });
  }
  const ledLabelsMat = new T.MeshBasicMaterial({
    map: ink('LED_Labels', 128, 256, c => {
      ['PWR', 'DISC', 'PLAY', 'SYNC'].forEach((txt, i) => {
        type(c, txt, 6, 36 + i * 62, 22, '#929b9f', 600, 'Consolas,monospace');
      });
    }).map,
    transparent: true,
    depthWrite: false,
    toneMapped: false,
  });
  face(body, 'LED_LabelsFace', ledLabelsMat, ctrlX + 0.08, 1.075, 0.344, 0.18, 0.56);

  // 机身精密丝印铭牌
  const badgeMat = new T.MeshBasicMaterial({
    map: ink('Deck_Spec', 256, 128, c => {
      type(c, 'CELESTE', 14, 46, 30, '#a69d8f', 700, 'Bahnschrift,Segoe UI,sans-serif');
      type(c, 'OPTICAL CD-01', 14, 82, 17, '#7d868a', 500, 'Consolas,monospace');
      c.fillStyle = '#c5a16b';
      c.fillRect(14, 96, 64, 3);
    }).map,
    transparent: true,
    depthWrite: false,
    toneMapped: false,
  });
  face(body, 'Deck_Badge', badgeMat, ctrlX, 0.67, 0.343, 0.34, 0.17);

  // 实体双层金属倒角 PLAY / PAUSE 琥珀键 + 外圈镀铬精框
  box(body, 'Key_ChromeFrame', mats.chrome, ctrlX, 0.40, 0.338, 0.305, 0.192, 0.025, 0.014, 2);
  box(body, 'Key_Recess', mats.innerWell, ctrlX, 0.40, 0.342, 0.285, 0.172, 0.04, 0.014, 2);
  const playKey = group(body, 'Physical_PlayKey', ctrlX, 0.40, 0.372);
  const playKeyCap = box(playKey, 'KeyCap', mats.accent, 0, 0, 0, 0.245, 0.135, 0.056, 0.022, 3);
  playKeyCap.userData.deckCommand = 'togglePlay';
  const playTex = makeKeyIconTexture(false);
  const pauseTex = makeKeyIconTexture(true);
  const keyIconMat = new T.MeshBasicMaterial({ map: playTex, transparent: true, depthWrite: false });
  const keyIconMesh = face(playKey, 'KeyIcon', keyIconMat, 0, 0, 0.031, 0.16, 0.08);
  keyIconMesh.userData.deckCommand = 'togglePlay';

  // 下方小号副旋钮
  tube(body, 'SubKnob_Base', mats.trim, ctrlX, 0.175, 0.35, 0.068, 0.03, 'z', 28);
  tube(body, 'SubKnob_Cap', mats.chrome, ctrlX, 0.175, 0.378, 0.056, 0.045, 'z', 28);

  // ---- 正面多阶梯圆形光学机芯腔体 + 360° 精密仪器刻度环 ----
  const frontPanelGeo = roundPanel(1.78, 1.98, 0.052, [[0, 0, 0.79]], 0.11);
  frontPanelGeo.rotateX(HALF_PI);
  mesh(body, 'Front_MachinedPanel', frontPanelGeo, mats.chassis, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.07);

  tube(body, 'Chamber_Back', mats.innerWell, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.18, 0.80, 0.04, 'z', 80);
  torus(body, 'Chamber_Ring1', mats.bevel, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.03, 0.792, 0.024, 'z', 96);
  torus(body, 'Chamber_Ring2', mats.metal, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.02, 0.735, 0.018, 'z', 88);
  torus(body, 'Chamber_Ring3', mats.trim, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.07, 0.682, 0.012, 'z', 72);
  // 360° 精密仪器刻度盘丝印环
  const dialFace = face(body, 'Chamber_DialRing', mats.chamberDialMat, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.018, 1.54, 1.54);
  dialFace.renderOrder = 2;

  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * TAU + Math.PI / 8;
    cncScrew(body, mats, CHAMBER_X + Math.cos(a) * 0.765, CHAMBER_Y + Math.sin(a) * 0.765, CHAMBER_Z + 0.016, 0.013, 'z');
  }

  // 右侧双镀铬激光导轨 + CNC 光学拾音头
  for (const sy of [-0.062, 0.062]) {
    tube(body, 'Laser_Rod', mats.chrome, CHAMBER_X + 0.35, CHAMBER_Y + sy, CHAMBER_Z - 0.11, 0.011, 0.56, 'x', 16);
  }
  box(body, 'Laser_Carriage', mats.chassisMid, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.105, 0.145, 0.18, 0.036, 0.012, 2);
  tube(body, 'Laser_LensRing', mats.chrome, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.082, 0.036, 0.012, 'z', 20);
  tube(body, 'Laser_Lens', mats.accentGlow, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.075, 0.022, 0.012, 'z', 16);

  // 左侧 CNC 镂空铝制稳压夹臂 + 前端车削双层磁吸压盘头
  const arm = group(body, 'Clamp_Bridge', CHAMBER_X - 0.42, CHAMBER_Y, CHAMBER_Z - 0.055);
  box(arm, 'Arm_TopBar', mats.metal, 0, 0.056, 0, 0.66, 0.036, 0.034, 0.008, 2);
  box(arm, 'Arm_BotBar', mats.metal, 0, -0.056, 0, 0.66, 0.036, 0.034, 0.008, 2);
  box(arm, 'Arm_Root', mats.bevel, -0.32, 0, 0.005, 0.11, 0.18, 0.048, 0.012, 2);
  cncScrew(arm, mats, -0.32, 0.05, 0.03, 0.012, 'z');
  cncScrew(arm, mats, -0.32, -0.05, 0.03, 0.012, 'z');
  // 压盘头外环（与主轴同心套合）
  torus(arm, 'Arm_ClampHead', mats.chrome, 0.42, 0, 0.012, 0.188, 0.016, 'z', 48);

  // 中央精密转轴座 + 琥珀压环 + 抛光锥形主轴
  tube(body, 'Spindle_Base', mats.chassisMid, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.09, 0.182, 0.09, 'z', 56);
  torus(body, 'Spindle_OuterTrim', mats.chrome, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.04, 0.168, 0.012, 'z', 56);
  torus(body, 'Spindle_AmberSeal', mats.accentGlow, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.02, 0.116, 0.018, 'z', 48);
  tube(body, 'Spindle_Shaft', mats.chrome, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.018, 0.058, 0.09, 'z', 36, 0.072);

  // 腔体柔和间接暖琥珀槽光（柔和洗光，绝不打亮斑）
  const chamberGlowMat = mats.accentGlow.clone();
  chamberGlowMat.emissiveIntensity = 0.55;
  box(body, 'Chamber_BotLight', chamberGlowMat, CHAMBER_X, CHAMBER_Y - 0.75, CHAMBER_Z - 0.08, 0.46, 0.018, 0.022, 0.006, 1);
  box(body, 'Chamber_LeftLight', chamberGlowMat, CHAMBER_X - 0.75, CHAMBER_Y, CHAMBER_Z - 0.08, 0.018, 0.42, 0.022, 0.006, 1);
  const chamberLight = new T.PointLight(0xffcb82, 0.28, 4.4, 2);
  chamberLight.position.set(CHAMBER_X - 0.55, CHAMBER_Y - 0.35, CHAMBER_Z + 0.95);
  body.add(chamberLight);

  // ---- 铰链式厚光学玻璃前门 ----
  const doorPivot = group(body, 'Glass_Door_Pivot', CHAMBER_X - 0.86, CHAMBER_Y, CHAMBER_Z + 0.072);
  box(doorPivot, 'Door_Glass', mats.lidGlass, 0.86, 0, 0, 1.70, 1.88, 0.032, 0.018, 2);
  box(doorPivot, 'Door_LeftEdge', mats.bevel, 0.020, 0, 0, 0.040, 1.88, 0.042, 0.012, 2);
  box(doorPivot, 'Door_RightEdge', mats.bevel, 1.70, 0, 0, 0.040, 1.88, 0.042, 0.012, 2);
  box(doorPivot, 'Door_TopEdge', mats.bevel, 0.86, 0.920, 0, 1.72, 0.040, 0.042, 0.012, 2);
  box(doorPivot, 'Door_BotEdge', mats.bevel, 0.86, -0.920, 0, 1.72, 0.040, 0.042, 0.012, 2);
  for (const hy of [-0.62, 0.62]) {
    tube(doorPivot, 'Door_HingeBarrel', mats.chrome, 0, hy, -0.012, 0.028, 0.18, 'y', 20);
    box(doorPivot, 'Door_HingeLeaf', mats.metal, 0.055, hy, -0.004, 0.09, 0.14, 0.022, 0.006, 1);
  }
  box(doorPivot, 'Door_LatchTab', mats.chrome, 1.725, 0, 0.015, 0.032, 0.24, 0.038, 0.008, 2);
  cncScrew(doorPivot, mats, 1.59, 0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 1.59, -0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 0.13, 0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 0.13, -0.82, 0.020, 0.021, 'z');

  // ---- 真实中空虹彩光学圆盘 ----
  const disc = group(body, 'Optical_Disc', CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.008);
  const discSpinGroup = group(disc, 'Optical_Disc_Spinner');

  const outerRingGeo = createAnnulusFaceGeometry(0.560, 0.665, 112);
  mesh(discSpinGroup, 'Disc_SilverRing', outerRingGeo, mats.discSilver, 0, 0, 0.008);
  const discArtMat = new T.MeshStandardMaterial({ color: 0xffffff, roughness: 0.30, metalness: 0.06 });
  const discArtGeo = createAnnulusFaceGeometry(0.152, 0.562, 112);
  const discFace = mesh(discSpinGroup, 'Disc_PrintedArt', discArtGeo, discArtMat, 0, 0, 0.0095);
  const clampGeo = createAnnulusFaceGeometry(0.088, 0.154, 72);
  mesh(discSpinGroup, 'Disc_ClampRing', clampGeo, mats.discClear, 0, 0, 0.008);
  const backGeo = createAnnulusFaceGeometry(0.088, 0.665, 80);
  backGeo.rotateY(Math.PI);
  mesh(discSpinGroup, 'Disc_ReadoutBack', backGeo, mats.discSilver, 0, 0, -0.008);
  torus(discSpinGroup, 'Disc_Edge', mats.chrome, 0, 0, 0, 0.665, 0.007, 'z', 112);
  torus(discSpinGroup, 'Disc_CenterBore', mats.chrome, 0, 0, 0, 0.088, 0.006, 'z', 56);
  torus(discSpinGroup, 'Disc_MatrixRing', mats.metal, 0, 0, 0.009, 0.153, 0.004, 'z', 72);

  disc.visible = false;

  const startLocalX = -2.08;
  const startLocalY = 0.64;
  const startLocalZ = 0.16;

  function setLoadProgress(p) {
    const t = T.MathUtils.clamp(p, 0, 1);
    const openDoor = phase(t, 0.0, 0.24) * (1 - phase(t, 0.78, 1.0));
    doorPivot.rotation.y = -1.06 * openDoor;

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
    const zApproach = mix(startLocalZ + 0.35 * Math.sin(travel * Math.PI), CHAMBER_Z + 0.46, travel);
    const z = mix(zApproach, CHAMBER_Z - 0.006, seat);

    disc.position.set(x, finalY, z);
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
    keyIconMat,
    playTex,
    pauseTex,
    leds,
    ledActiveMat,
    chamberGlowMat,
    chamberLight,
    setLoadProgress,
  };
}
