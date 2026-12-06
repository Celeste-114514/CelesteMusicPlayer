// 三层唱片室旗舰级工业模型库（Rhine 风格深度精修版）
// 核心升级：
// 1. 程序化拉丝铝、阳极氧化微颗粒、竖纹光学玻璃、精密丝印角标与光盘虹彩衍射纹理
// 2. 工作室级软箱环境反射（PMREM），让倒角金属与透明光学玻璃拉出锐利棚拍亮边
// 3. 第一层：双层结构直立档案柜 + CNC 铭牌头像框 + 莫兰迪建筑色实体 CD 侧脊 + 竖纹玻璃前窗 + 拉手条
// 4. 第二层：双槽拉丝铝陈列托轨 + 真实铰链肋条透明光学 CD 盒 + 精密丝印校准角标
// 5. 第三层：18° 斜切顶肩旗舰立式透明橱窗 CD 机（3 层车削金属环、镂空稳压臂、滚花旋钮、真实中空虹彩光盘）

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
    plateBg: '#192126',
    plateCardBg: '#212b31',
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
    envInt: 0.92,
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
    plateCardBg: '#ebe5db',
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
// 工作室软箱环境贴图（给金属倒角与玻璃边缘拉出高端棚拍高光）
// =========================================================================
export function createStudioEnvironment(renderer, mode = 'dark') {
  const dark = mode === 'dark';
  const cv = document.createElement('canvas');
  cv.width = 1024;
  cv.height = 512;
  const g = cv.getContext('2d');

  // 基础环境明暗梯度
  const bg = g.createLinearGradient(0, 0, 0, 512);
  if (dark) {
    bg.addColorStop(0.0, '#364147');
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
  g.fillRect(0, 0, 1024, 512);

  // 1. 顶部主长条柔光箱（勾勒水平金属倒角和透明玻璃上檐）
  const topBox = g.createLinearGradient(0, 18, 0, 118);
  topBox.addColorStop(0, 'rgba(255,248,236,0)');
  topBox.addColorStop(0.45, dark ? 'rgba(255,246,232,0.92)' : 'rgba(255,253,248,0.95)');
  topBox.addColorStop(1, 'rgba(255,248,236,0)');
  g.fillStyle = topBox;
  g.fillRect(140, 18, 744, 100);

  // 2. 左上暖白主柔光箱（照亮机身正面与旋钮）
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
  softBlob(260, 150, 210, 120, dark ? 'rgba(255,232,196,0.95)' : 'rgba(255,250,240,0.90)');
  // 3. 右侧冷灰竖条反光带（给立式 CD 机右侧与透明门勾出锋利竖亮边）
  softBlob(790, 195, 130, 175, dark ? 'rgba(180,214,238,0.68)' : 'rgba(232,244,255,0.72)');
  // 4. 暖琥珀微光点（呼应 Rhine 琥珀光导）
  softBlob(530, 240, 140, 65, dark ? 'rgba(218,176,112,0.34)' : 'rgba(196,154,96,0.22)');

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
// 程序化表面肌理贴图生成器（一次生成、全场景复用）
// =========================================================================
function makeProceduralTextures() {
  // 1. 横向细拉丝金属纹（roughness + bump）
  const brushedCv = document.createElement('canvas');
  brushedCv.width = 512;
  brushedCv.height = 512;
  const bg = brushedCv.getContext('2d');
  bg.fillStyle = '#c8c8c8';
  bg.fillRect(0, 0, 512, 512);
  for (let y = 0; y < 512; y++) {
    const base = 188 + Math.sin(y * 0.41) * 10 + (Math.random() - 0.5) * 34;
    bg.fillStyle = `rgb(${base | 0},${base | 0},${base | 0})`;
    bg.fillRect(0, y, 512, 1);
  }
  for (let i = 0; i < 420; i++) {
    const y = Math.random() * 512;
    const x = Math.random() * 512;
    const len = 40 + Math.random() * 190;
    const v = Math.random() > 0.5 ? 236 : 152;
    bg.fillStyle = `rgba(${v},${v},${v},0.16)`;
    bg.fillRect(x, y, len, 1);
  }
  const brushed = new T.CanvasTexture(brushedCv);
  brushed.wrapS = brushed.wrapT = T.RepeatWrapping;
  brushed.repeat.set(2, 2);

  // 2. 细喷砂阳极氧化颗粒纹
  const grainCv = document.createElement('canvas');
  grainCv.width = grainCv.height = 256;
  const gg = grainCv.getContext('2d');
  const img = gg.createImageData(256, 256);
  for (let i = 0; i < img.data.length; i += 4) {
    const v = 196 + ((Math.random() * 56) | 0);
    img.data[i] = img.data[i + 1] = img.data[i + 2] = v;
    img.data[i + 3] = 255;
  }
  gg.putImageData(img, 0, 0);
  const grain = new T.CanvasTexture(grainCv);
  grain.wrapS = grain.wrapT = T.RepeatWrapping;
  grain.repeat.set(3, 3);

  // 3. 竖向光学棱纹玻璃（第一层抽屉前窗 bumpMap）
  const ribCv = document.createElement('canvas');
  ribCv.width = 256;
  ribCv.height = 64;
  const rg = ribCv.getContext('2d');
  for (let x = 0; x < 256; x++) {
    const wave = Math.sin((x / 256) * TAU * 36) * 0.5 + 0.5;
    const v = (90 + wave * 155) | 0;
    rg.fillStyle = `rgb(${v},${v},${v})`;
    rg.fillRect(x, 0, 1, 64);
  }
  const ribbed = new T.CanvasTexture(ribCv);
  ribbed.wrapS = ribbed.wrapT = T.RepeatWrapping;
  ribbed.repeat.set(2, 1);

  // 4. Rhine 光学 CD 盒精密透明丝印角标（致敬 Rhine-Music-Database detail_dark）
  const decalCv = document.createElement('canvas');
  decalCv.width = decalCv.height = 512;
  const dg = decalCv.getContext('2d');
  dg.clearRect(0, 0, 512, 512);
  dg.strokeStyle = 'rgba(235, 232, 224, 0.42)';
  dg.lineWidth = 2;
  // 极细内框边线
  dg.strokeRect(18, 18, 476, 476);
  // 角落精密十字校准标
  const drawCross = (cx, cy, s) => {
    dg.beginPath();
    dg.moveTo(cx - s, cy); dg.lineTo(cx + s, cy);
    dg.moveTo(cx, cy - s); dg.lineTo(cx, cy + s);
    dg.stroke();
  };
  dg.strokeStyle = 'rgba(242, 238, 228, 0.65)';
  drawCross(480, 32, 7);
  drawCross(32, 480, 7);
  drawCross(480, 480, 5);
  // 右下 7 条微斜光学槽刻线
  dg.strokeStyle = 'rgba(225, 220, 210, 0.36)';
  dg.lineWidth = 2.5;
  for (let i = 0; i < 7; i++) {
    const x = 398 + i * 11;
    dg.beginPath();
    dg.moveTo(x, 482);
    dg.lineTo(x + 7, 468);
    dg.stroke();
  }
  const caseDecal = new T.CanvasTexture(decalCv);
  caseDecal.colorSpace = T.SRGBColorSpace;
  caseDecal.anisotropy = 8;

  // 5. 光盘外环金属径向拉丝 + 微弱光学虹彩衍射层
  const discCv = document.createElement('canvas');
  discCv.width = discCv.height = 512;
  const cg = discCv.getContext('2d');
  cg.translate(256, 256);
  cg.fillStyle = '#c8cdd0';
  cg.fillRect(-256, -256, 512, 512);
  // 极淡双对称光学虹彩扇区（像真实 CD-R / 铝层盘面）
  for (let a = 0; a < 360; a += 2) {
    const rad = (a * Math.PI) / 180;
    const beam = Math.pow(Math.abs(Math.sin(rad * 2 + 0.5)), 4);
    const hue = (a * 1.6 + 190) % 360;
    cg.strokeStyle = `hsla(${hue}, 38%, 74%, ${0.06 + beam * 0.24})`;
    cg.lineWidth = 5;
    cg.beginPath();
    cg.moveTo(0, 0);
    cg.lineTo(Math.cos(rad) * 260, Math.sin(rad) * 260);
    cg.stroke();
  }
  // 同心细密数据轨道刻纹
  for (let r = 64; r < 254; r += 3) {
    cg.strokeStyle = r % 9 === 0 ? 'rgba(255,255,255,0.14)' : 'rgba(20,26,30,0.08)';
    cg.lineWidth = 1;
    cg.beginPath();
    cg.arc(0, 0, r, 0, TAU);
    cg.stroke();
  }
  const discIridescent = new T.CanvasTexture(discCv);
  discIridescent.colorSpace = T.SRGBColorSpace;
  discIridescent.anisotropy = 8;

  return { brushed, grain, ribbed, caseDecal, discIridescent };
}

export function createMaterials(initialTheme = 'dark') {
  const p = THEME_PALETTES[initialTheme] || THEME_PALETTES.dark;
  const tex = makeProceduralTextures();

  // 拉丝阳极氧化铝主外壳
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
    metalness: 0.72,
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
    roughness: 0.12,
    metalness: 0.96,
  });
  const desk = new T.MeshStandardMaterial({
    color: p.desk,
    roughness: 0.58,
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
  // 第一层抽屉竖纹磨砂光学玻璃
  const drawerGlass = new T.MeshPhysicalMaterial({
    color: p.frostColor,
    roughness: 0.26,
    metalness: 0.04,
    transparent: true,
    opacity: 0.22,
    clearcoat: 1.0,
    clearcoatRoughness: 0.08,
    bumpMap: tex.ribbed,
    bumpScale: 0.006,
    depthWrite: false,
  });
  // 第三层 CD 机厚光学玻璃门
  const lidGlass = new T.MeshPhysicalMaterial({
    color: p.glassTint,
    roughness: 0.04,
    metalness: 0.02,
    transparent: true,
    opacity: 0.20,
    clearcoat: 1.0,
    clearcoatRoughness: 0.03,
    depthWrite: false,
  });
  // 唱片盒透明折射亚克力边框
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
    accent, accentGlow, drawerGlass, lidGlass, caseRimGlass, caseDecalMat, discSilver, discClear,
    applyTheme(mode) {
      const t = THEME_PALETTES[mode] || THEME_PALETTES.dark;
      chassis.color.setHex(t.chassis);
      chassis.metalness = mode === 'dark' ? 0.42 : 0.16;
      chassisMid.color.setHex(t.chassisMid);
      chassisMid.metalness = mode === 'dark' ? 0.34 : 0.12;
      chassisDark.color.setHex(t.chassisDark);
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
      drawerGlass.opacity = mode === 'dark' ? 0.22 : 0.28;
      lidGlass.color.setHex(t.glassTint);
      lidGlass.opacity = mode === 'dark' ? 0.20 : 0.18;
      caseRimGlass.color.setHex(t.glassTint);
      caseDecalMat.opacity = mode === 'dark' ? 0.44 : 0.26;
    },
    disposeTextures() {
      Object.values(tex).forEach(t => t.dispose?.());
    },
  };
}

// CNC 沉头内六角螺钉（外圈垫圈 + 金属螺头 + 中心深孔）
function cncScrew(parent, mats, x, y, z, r = 0.022, axis = 'z') {
  tube(parent, 'Washer', mats.chassisDark, x, y, z, r * 1.48, 0.008, axis, 20);
  const o1 = axis === 'z' ? [0, 0, 0.004] : [0, 0.004, 0];
  const o2 = axis === 'z' ? [0, 0, 0.009] : [0, 0.009, 0];
  tube(parent, 'Head', mats.chrome, x + o1[0], y + o1[1], z + o1[2], r, 0.008, axis, 20);
  tube(parent, 'Hex', mats.innerWell, x + o2[0], y + o2[1], z + o2[2], r * 0.45, 0.004, axis, 6);
}

// Rhine 风格默认封面占位衬纸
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

// 绘制第一层精细抽屉铭牌（保留高清艺术家小方头像 + 精致排版刻度）
export function drawDrawerPlate(meshObj, entry, rankIndex, portrait, mode = 'dark', isFocused = false) {
  const tex = meshObj.material.map;
  const cv = tex.image;
  const ctx = cv.getContext('2d');
  const p = THEME_PALETTES[mode] || THEME_PALETTES.dark;
  const W = cv.width, H = cv.height;

  ctx.fillStyle = isFocused ? p.plateCardBg : p.plateBg;
  ctx.fillRect(0, 0, W, H);

  // 顶部极细刻度装饰线
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.fillRect(0, 0, W, isFocused ? 5 : 2);
  ctx.fillRect(0, H - 2, W, 2);

  if (!entry) {
    tex.needsUpdate = true;
    return;
  }

  // 左侧内嵌头像框（带精密细框与微弱内阴影）
  const avSize = 186, avX = 34, avY = Math.round((H - avSize) / 2);
  ctx.fillStyle = p.plateAvatarBg;
  ctx.fillRect(avX, avY, avSize, avSize);

  if (portrait && portrait.naturalWidth > 0) {
    const sw = portrait.naturalWidth, sh = portrait.naturalHeight;
    const side = Math.min(sw, sh);
    ctx.drawImage(portrait, (sw - side) / 2, (sh - side) / 2, side, side, avX, avY, avSize, avSize);
  } else {
    ctx.fillStyle = p.plateSub;
    ctx.font = '600 76px "Segoe UI","Microsoft YaHei UI",sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const ch = Array.from(String(entry.name || '?').trim())[0] || '?';
    ctx.fillText(ch.toUpperCase(), avX + avSize / 2, avY + avSize / 2 + 4);
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
  }
  ctx.strokeStyle = isFocused ? p.plateIndex : p.plateBorder;
  ctx.lineWidth = isFocused ? 4 : 2;
  ctx.strokeRect(avX, avY, avSize, avSize);

  // 右侧排字
  const tx = avX + avSize + 36;
  const maxW = W - tx - 118;

  // 细小标签行
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateSub;
  ctx.font = '600 26px "Bahnschrift","Segoe UI",monospace';
  ctx.fillText(`UNIT ${String(rankIndex + 1).padStart(2, '0')}  ·  ${entry.albums.length} ALBUMS`, tx, 78, maxW);

  // 艺术家大标题
  ctx.fillStyle = p.plateTitle;
  ctx.font = '600 62px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(String(entry.name || ''), tx, 158, maxW);

  // 底部极细标尺刻度 + 专辑数中文
  ctx.fillStyle = p.plateBorder;
  ctx.fillRect(tx, 184, Math.min(maxW, 380), 2);
  ctx.fillStyle = p.plateSub;
  ctx.font = '400 28px "Segoe UI","Microsoft YaHei UI",sans-serif';
  ctx.fillText(`${entry.albums.length} 张专辑`, tx, 224, maxW);

  // 右上编号
  ctx.fillStyle = isFocused ? p.plateIndex : p.plateSub;
  ctx.font = '600 34px "Bahnschrift","Segoe UI",monospace';
  ctx.textAlign = 'right';
  ctx.fillText(`#${String(rankIndex + 1).padStart(2, '0')}`, W - 30, 82);
  ctx.textAlign = 'left';

  tex.needsUpdate = true;
}

// =========================================================================
// 1. 第一层：旗舰直立艺术家档案抽屉柜
// =========================================================================
export function buildArtistCabinet(parent, mats) {
  const cabinet = group(parent, 'Artist_Archive_Cabinet');

  const CAB_W = 4.52;
  const CAB_D = 1.44;
  const FOOT_H = 0.09;
  const PLINTH_H = 0.16;
  const DRAWER_PITCH = 0.54;
  const CAB_INNER_H = VISIBLE_DRAWERS * DRAWER_PITCH + 0.16;
  const TOP_Y = FOOT_H + PLINTH_H + CAB_INNER_H + 0.08;

  // 4 枚 CNC 防震脚钉（柜体轻盈落地，自然投下接触影）
  for (const sx of [-CAB_W / 2 + 0.24, CAB_W / 2 - 0.24]) {
    for (const sz of [-CAB_D / 2 + 0.22, CAB_D / 2 - 0.22]) {
      tube(cabinet, 'CabFootRubber', mats.innerWell, sx, 0.025, sz, 0.11, 0.05, 'y', 24);
      tube(cabinet, 'CabFootRing', mats.metal, sx, 0.065, sz, 0.125, 0.045, 'y', 24);
    }
  }

  // 内收踢脚基座 + 底部倒角大台板
  box(cabinet, 'Cabinet_Plinth', mats.chassisDark, 0, FOOT_H + PLINTH_H / 2, -0.04, CAB_W - 0.16, PLINTH_H, CAB_D - 0.16, 0.02, 2);
  box(cabinet, 'Cabinet_BaseSlab', mats.chassis, 0, FOOT_H + PLINTH_H + 0.045, 0, CAB_W + 0.12, 0.09, CAB_D + 0.08, 0.026, 3);
  box(cabinet, 'Cabinet_BaseEdge', mats.bevel, 0, FOOT_H + PLINTH_H + 0.09, CAB_D / 2 + 0.035, CAB_W + 0.06, 0.015, 0.02, 0.005, 1);

  // 双阶梯工业顶盖 + 细金属嵌边 + 4 枚 CNC 沉头螺钉
  box(cabinet, 'Cabinet_TopSlab', mats.chassis, 0, TOP_Y, 0.01, CAB_W + 0.14, 0.11, CAB_D + 0.10, 0.028, 3);
  box(cabinet, 'Cabinet_TopInlay', mats.chassisMid, 0, TOP_Y + 0.058, 0.01, CAB_W - 0.16, 0.024, CAB_D - 0.16, 0.012, 2);
  box(cabinet, 'Cabinet_TopTrim', mats.bevel, 0, TOP_Y - 0.058, CAB_D / 2 + 0.04, CAB_W + 0.06, 0.018, 0.022, 0.006, 2);

  // 左右双层结构侧壁（外框 + 深色减震腰槽 + 内金属导轨柱）
  const wallMidY = FOOT_H + PLINTH_H + CAB_INNER_H / 2 + 0.04;
  for (const s of [-1, 1]) {
    box(cabinet, 'Cabinet_SideOuter', mats.chassis, s * (CAB_W / 2 + 0.065), wallMidY, 0, 0.13, CAB_INNER_H + 0.12, CAB_D + 0.06, 0.024, 3);
    box(cabinet, 'Cabinet_SideGroove', mats.chassisDark, s * (CAB_W / 2 + 0.128), wallMidY, 0, 0.016, CAB_INNER_H - 0.24, CAB_D * 0.72, 0.006, 1);
    box(cabinet, 'Cabinet_SideTrim', mats.metal, s * (CAB_W / 2 - 0.005), wallMidY, CAB_D / 2 + 0.01, 0.024, CAB_INNER_H + 0.02, 0.032, 0.006, 2);
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y + 0.055, CAB_D / 2 - 0.10, 0.024, 'y');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y + 0.055, -CAB_D / 2 + 0.10, 0.024, 'y');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), TOP_Y - 0.01, CAB_D / 2 + 0.052, 0.020, 'z');
    cncScrew(cabinet, mats, s * (CAB_W / 2 + 0.065), FOOT_H + PLINTH_H + 0.05, CAB_D / 2 + 0.042, 0.020, 'z');
  }

  // 深色吸光背板
  box(cabinet, 'Cabinet_Back', mats.innerWell, 0, wallMidY, -CAB_D / 2 + 0.05, CAB_W, CAB_INNER_H + 0.04, 0.06, 0.01, 1);

  // 每层金属隔板 + 前沿抛光亮边
  for (let i = 0; i <= VISIBLE_DRAWERS; i++) {
    const y = FOOT_H + PLINTH_H + 0.10 + i * DRAWER_PITCH;
    box(cabinet, `Shelf_Divider_${i}`, mats.chassisDark, 0, y, -0.02, CAB_W - 0.04, 0.026, CAB_D - 0.06, 0.006, 1);
    box(cabinet, `Shelf_Edge_${i}`, mats.trim, 0, y, CAB_D / 2 - 0.02, CAB_W - 0.04, 0.014, 0.018, 0.004, 1);
  }

  // 7 个虚拟抽屉槽位
  const drawers = [];
  const DRAWER_W = CAB_W - 0.16;
  const DRAWER_H = 0.445;
  const BASE_Z = CAB_D / 2 - 0.055;

  for (let slot = 0; slot < VISIBLE_DRAWERS; slot++) {
    const centerY = FOOT_H + PLINTH_H + 0.10 + (VISIBLE_DRAWERS - 1 - slot + 0.5) * DRAWER_PITCH;
    const dGroup = group(cabinet, `Artist_Drawer_${slot}`, 0, centerY, BASE_Z);

    // 抽屉底托 + 两侧精密伸缩导轨 + 端盖
    box(dGroup, 'Drawer_Bed', mats.chassisDark, 0, -DRAWER_H / 2 + 0.026, -0.45, DRAWER_W - 0.08, 0.036, 0.90, 0.008, 1);
    for (const s of [-1, 1]) {
      box(dGroup, 'Drawer_Rail', mats.chrome, s * (DRAWER_W / 2 - 0.018), -0.04, -0.45, 0.022, 0.052, 0.92, 0.006, 1);
      box(dGroup, 'Drawer_EndCap', mats.chassisMid, s * (DRAWER_W / 2 - 0.028), 0, 0.012, 0.056, DRAWER_H, 0.125, 0.012, 2);
    }

    // 抽屉上下 CNC 边框条
    box(dGroup, 'Drawer_TopBar', mats.trim, 0, DRAWER_H / 2 - 0.017, 0.014, DRAWER_W, 0.034, 0.115, 0.009, 2);
    box(dGroup, 'Drawer_BotBar', mats.trim, 0, -DRAWER_H / 2 + 0.017, 0.014, DRAWER_W, 0.034, 0.115, 0.009, 2);

    // 左边缘 Rhine 琥珀光导条
    const guideMat = mats.accentGlow.clone();
    guideMat.emissiveIntensity = 0.0;
    guideMat.opacity = 0.15;
    guideMat.transparent = true;
    const lightguide = box(dGroup, 'Drawer_Lightguide', guideMat, -DRAWER_W / 2 - 0.012, 0, 0.052, 0.032, DRAWER_H * 0.76, 0.04, 0.008, 2);

    // 左半区微凸 CNC 铭牌框架 + 2× 高清铭牌纹理（保留艺术家头像）
    const plateW = DRAWER_W * 0.485;
    const plateX = -DRAWER_W * 0.246;
    const plateCanvas = document.createElement('canvas');
    plateCanvas.width = 1024;
    plateCanvas.height = 256;
    const plateTex = new T.CanvasTexture(plateCanvas);
    plateTex.colorSpace = T.SRGBColorSpace;
    plateTex.anisotropy = 8;
    const plateMat = new T.MeshStandardMaterial({ map: plateTex, roughness: 0.42, metalness: 0.08 });
    box(dGroup, 'Plate_Bezel', mats.chassis, plateX, 0, 0.044, plateW, DRAWER_H - 0.046, 0.044, 0.012, 2);
    const plate = face(dGroup, 'Artist_Plate', plateMat, plateX, 0, 0.068, plateW - 0.04, DRAWER_H - 0.072);

    // 右半区实体唱片侧脊舱（每根侧脊自带顶帽 + 细白顶标线，真实 CD 盒立体节奏）
    const spineBayW = DRAWER_W * 0.445;
    const spineOriginX = DRAWER_W * 0.235;
    box(dGroup, 'Spine_BayBack', mats.innerWell, spineOriginX, 0, -0.54, spineBayW + 0.04, DRAWER_H - 0.07, 0.04, 0.006, 1);

    const spines = [];
    for (let k = 0; k < MAX_SPINES; k++) {
      const spGroup = group(dGroup, `SpineGrp_${k}`, spineOriginX, -0.01, -0.22);
      const sMat = new T.MeshStandardMaterial({ color: 0x6f7572, roughness: 0.50, metalness: 0.16, roughnessMap: mats.tex.grain });
      const bodyMesh = box(spGroup, 'SpineBody', sMat, 0, 0, 0, 0.078, DRAWER_H - 0.11, 0.54, 0.009, 2);
      // 顶部透明亚克力帽檐（模拟真 CD 盒上沿反光）
      box(spGroup, 'SpineCap', mats.bevel, 0, (DRAWER_H - 0.11) / 2 + 0.006, 0.01, 0.080, 0.012, 0.55, 0.004, 1);
      // 正面细微丝印白条
      box(spGroup, 'SpineLabel', mats.bevel, 0, 0.06, 0.273, 0.052, 0.036, 0.005, 0.002, 1);
      spGroup.userData = { mat: sMat, bodyMesh };
      spines.push(spGroup);
    }

    // 右半区竖纹磨砂光学亚克力前窗 + 右端 CNC 拉手竖杆
    box(dGroup, 'Drawer_FrontGlass', mats.drawerGlass, spineOriginX, 0, 0.056, spineBayW + 0.04, DRAWER_H - 0.06, 0.022, 0.008, 2);
    box(dGroup, 'Drawer_HandleBar', mats.chrome, DRAWER_W / 2 - 0.072, 0, 0.076, 0.022, DRAWER_H * 0.56, 0.026, 0.007, 2);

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
// 2. 第二层：双槽拉丝铝展阅架 + 旗舰级光学 CD 盒池
// =========================================================================
function createAlbumCase(parent, mats, index, withOpenSlot = false) {
  const g = group(parent, `Album_Case_${index}`);
  const W = 1.30, H = 1.28, D = 0.102;

  // 实体背壳 + 外围透明亚克力折边
  box(g, 'Case_Back', mats.caseBack, 0, 0, -D * 0.34, W, H, D * 0.36, 0.018, 2);

  // 左侧彩色内衬脊 + 标志性透明竖肋铰链脊
  const spineMat = new T.MeshStandardMaterial({ color: 0x767c78, roughness: 0.44, metalness: 0.18, roughnessMap: mats.tex.grain });
  const spine = box(g, 'Case_Spine', spineMat, -W / 2 + 0.048, 0, -0.004, 0.086, H * 0.96, D * 0.86, 0.01, 2);
  box(g, 'Case_LeftAcrylic', mats.caseRimGlass, -W / 2 + 0.044, 0, 0.002, 0.094, H * 0.99, D * 1.02, 0.012, 2);
  // 左侧透明细竖肋条（真实 CD 盒左侧特征）
  for (let r = 0; r < 6; r++) {
    box(g, `Case_Rib_${r}`, mats.bevel, -W / 2 + 0.012 + r * 0.014, 0, D * 0.51, 0.004, H * 0.90, 0.006, 0.001, 1);
  }
  // 上下两枚金属铰链销
  for (const hy of [-H * 0.34, H * 0.34]) {
    box(g, 'Case_HingePin', mats.metal, -W / 2 + 0.004, hy, D * 0.20, 0.022, 0.068, 0.032, 0.005, 1);
  }

  // 专辑封面高清印刷面
  const coverMat = new T.MeshStandardMaterial({
    color: 0xffffff,
    roughness: 0.38,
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

  // 盒面精密透明丝印角标层（极细十字 `+` 与光学刻线，绝不挡封面）
  const decalFace = face(g, 'Case_Decal', mats.caseDecalMat, 0.042, 0, D * 0.495, W * 0.89, H * 0.925);
  decalFace.renderOrder = 3;

  // 右/上/下透明高光倒角边檐
  box(g, 'Case_RightRim', mats.caseRimGlass, W / 2 - 0.014, 0, 0.004, 0.028, H * 0.98, D * 0.98, 0.008, 2);
  if (!withOpenSlot) {
    box(g, 'Case_TopRim', mats.caseRimGlass, 0.02, H / 2 - 0.014, 0.004, W * 0.96, 0.026, D * 0.98, 0.008, 2);
  }
  box(g, 'Case_BotRim', mats.caseRimGlass, 0.02, -H / 2 + 0.014, 0.004, W * 0.96, 0.026, D * 0.98, 0.008, 2);

  // 右上 / 左下 CNC 齐平螺钉（RhineLabUI 标志性工业语汇）
  cncScrew(g, mats, W / 2 - 0.068, H / 2 - 0.068, D * 0.49, 0.016, 'z');
  cncScrew(g, mats, -W / 2 + 0.135, -H / 2 + 0.068, D * 0.49, 0.016, 'z');

  // 顶部左上角 Rhine 琥珀索引嵌片（仅选中项点亮）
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

  // 双槽精密拉丝铝陈列托架
  box(shelf, 'Shelf_BasePlate', mats.chassis, 0, 0.068, 0, 5.95, 0.115, 1.02, 0.024, 3);
  box(shelf, 'Shelf_RubberTrack', mats.innerWell, 0, 0.128, 0, 5.74, 0.014, 0.68, 0.004, 1);
  // 金属导轨刻线槽
  for (const z of [-0.26, 0.26]) {
    box(shelf, 'Shelf_RailLine', mats.metal, 0, 0.132, z, 5.72, 0.010, 0.016, 0.003, 1);
  }
  // 前后透明亚克力挡唇 + 抛光金属顶沿
  box(shelf, 'Shelf_FrontGlassLip', mats.drawerGlass, 0, 0.175, 0.48, 5.92, 0.135, 0.042, 0.012, 2);
  box(shelf, 'Shelf_FrontMetalCap', mats.bevel, 0, 0.245, 0.48, 5.92, 0.018, 0.046, 0.006, 2);
  box(shelf, 'Shelf_RearLip', mats.trim, 0, 0.155, -0.48, 5.92, 0.11, 0.042, 0.012, 2);
  // 左右端盖 + 左侧琥珀定位光条
  for (const s of [-1, 1]) {
    box(shelf, 'Shelf_EndBlock', mats.chassisMid, s * 2.97, 0.14, 0, 0.08, 0.22, 1.04, 0.018, 2);
    cncScrew(shelf, mats, s * 2.97, 0.14, 0.522, 0.018, 'z');
  }
  box(shelf, 'Shelf_AmberStrip', mats.accentGlow, -2.93, 0.16, 0.505, 0.036, 0.13, 0.022, 0.006, 1);

  const cases = [];
  for (let i = 0; i < ALBUM_POOL_SIZE; i++) {
    const c = createAlbumCase(shelf, mats, i, false);
    c.visible = false;
    cases.push(c);
  }

  return { shelf, cases };
}

// =========================================================================
// 3. 第三层：旗舰立式透明橱窗光学 CD 机（18° 斜切顶肩 + 镂空稳压臂 + 滚花旋钮）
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

  // ---- 左侧停靠专辑盒 CNC 斜角展示座（第三层升起展示） ----
  const dock = group(deckRoot, 'Docked_Album_Cradle', -1.86, 0, 0.08);
  dock.rotation.y = 0.24;
  box(dock, 'Dock_Base', mats.chassis, 0, 0.07, 0, 1.52, 0.12, 0.52, 0.025, 3);
  box(dock, 'Dock_Groove', mats.innerWell, 0, 0.132, 0, 1.38, 0.014, 0.22, 0.004, 1);
  box(dock, 'Dock_FrontLip', mats.drawerGlass, 0, 0.19, 0.16, 1.48, 0.14, 0.038, 0.012, 2);
  box(dock, 'Dock_FrontCap', mats.bevel, 0, 0.26, 0.16, 1.48, 0.014, 0.042, 0.005, 1);
  box(dock, 'Dock_BackRest', mats.trim, 0, 0.24, -0.15, 1.48, 0.22, 0.04, 0.012, 2);
  const dockedCase = createAlbumCase(dock, mats, 99, true);
  dockedCase.position.set(0, 0.78, 0);
  dockedCase.rotation.x = -0.06;
  dockedCase.userData.frontGlassMat.roughness = 0.05;
  dockedCase.userData.frontGlassMat.opacity = 0.14;

  // ---- 旗舰立式透明橱窗 CD 机本体 ----
  const unit = group(deckRoot, 'CD_Player_Unit', 0.22, 0, 0);

  // 4 枚双阶梯 CNC 隔震金属脚钉
  for (const sx of [-0.96, 0.96]) {
    for (const sz of [-0.30, 0.30]) {
      tube(unit, 'IsoPad', mats.innerWell, sx, 0.022, sz, 0.12, 0.044, 'y', 32);
      tube(unit, 'IsoCollar', mats.metal, sx, 0.068, sz, 0.135, 0.056, 'y', 32);
      torus(unit, 'IsoBevel', mats.chrome, sx, 0.044, sz, 0.132, 0.010, 'y', 32);
    }
  }

  // 双层金属底座台板 + 腰线凹槽
  box(unit, 'Deck_LowerPlinth', mats.chassisDark, 0, 0.125, 0, 2.34, 0.06, 0.86, 0.022, 2);
  box(unit, 'Deck_UpperPlinth', mats.chassis, 0, 0.185, 0, 2.38, 0.09, 0.90, 0.028, 3);
  box(unit, 'Deck_PlinthTrim', mats.bevel, 0, 0.23, 0.448, 2.32, 0.014, 0.016, 0.004, 1);

  // 微后仰立式机壳主体（7° 优雅倾角）
  const body = group(unit, 'Deck_TiltedBody', 0, 0.22, 0);
  body.rotation.x = -0.12;

  const BW = 2.32, BH = 2.12, BD = 0.68;
  const CHAMBER_X = -0.24;
  const CHAMBER_Y = 1.06;
  const CHAMBER_Z = BD / 2;

  // 双层叠构后箱体（主体 + 精密中框分模缝）
  box(body, 'Chassis_Rear', mats.chassisMid, 0, BH / 2, -0.14, BW - 0.04, BH - 0.04, BD * 0.56, 0.042, 3);
  box(body, 'Chassis_Seam', mats.innerWell, 0, BH / 2, 0.05, BW - 0.01, BH - 0.01, 0.03, 0.01, 1);
  box(body, 'Chassis_FrontFrame', mats.chassis, 0, BH / 2, 0.16, BW, BH, 0.24, 0.04, 3);

  // 18° 前倾 CNC 斜切散热顶肩（旗舰工业雕塑感核心！）
  const crown = group(body, 'Top_BevelCrown', 0, BH + 0.06, -0.06);
  crown.rotation.x = 0.22;
  box(crown, 'Crown_Plate', mats.chassis, 0, 0, 0, BW - 0.08, 0.11, BD * 0.72, 0.028, 3);
  // 双排 24 颗 CNC 精密散热孔阵列
  for (let row = 0; row < 2; row++) {
    for (let i = 0; i < 12; i++) {
      box(crown, `Vent_${row}_${i}`, mats.innerWell, -0.84 + i * 0.145, 0.056, -0.08 + row * 0.14, 0.075, 0.012, 0.07, 0.004, 1);
    }
  }

  // 右侧旗舰操控立柱（CNC 滚花旋钮 + 4 颗微孔状态灯 + 实体双层播放键 + 副旋钮）
  const ctrlX = BW / 2 - 0.25;
  box(body, 'Control_Column', mats.chassisMid, ctrlX, BH / 2, 0.20, 0.44, BH - 0.06, 0.28, 0.026, 3);
  box(body, 'Control_Seam', mats.innerWell, ctrlX - 0.228, BH / 2, 0.24, 0.022, BH - 0.04, 0.22, 0.005, 1);
  box(body, 'Control_HighlightEdge', mats.bevel, ctrlX - 0.214, BH / 2, 0.34, 0.012, BH - 0.08, 0.018, 0.004, 1);

  // 大号 CNC 滚花主旋钮（底部衬环 + 16 齿滚花环 + 拉丝顶盖 + 刻线）
  const knobY = BH - 0.42;
  tube(body, 'Knob_Well', mats.innerWell, ctrlX, knobY, 0.34, 0.155, 0.02, 'z', 40);
  tube(body, 'Knob_Base', mats.trim, ctrlX, knobY, 0.355, 0.145, 0.04, 'z', 40);
  tube(body, 'Knob_Barrel', mats.metal, ctrlX, knobY, 0.40, 0.128, 0.085, 'z', 48);
  torus(body, 'Knob_FrontChamfer', mats.chrome, ctrlX, knobY, 0.44, 0.122, 0.010, 'z', 48);
  for (let k = 0; k < 16; k++) {
    const a = (k / 16) * TAU;
    const knurl = box(body, `Knurl_${k}`, mats.chassisDark, ctrlX + Math.cos(a) * 0.128, knobY + Math.sin(a) * 0.128, 0.398, 0.010, 0.010, 0.068, 0.002, 1);
    knurl.rotation.z = a;
  }
  box(body, 'Knob_Pointer', mats.accent, ctrlX, knobY + 0.068, 0.446, 0.014, 0.056, 0.008, 0.003, 1);

  // 4 颗纵向精密微孔暖琥珀状态灯（逐级点亮）
  const ledIdleMat = new T.MeshStandardMaterial({ color: 0x5c6468, emissive: 0x262a2c, emissiveIntensity: 0.2, roughness: 0.3 });
  const ledActiveMat = new T.MeshStandardMaterial({ color: 0xd4ad72, emissive: 0xc5a16b, emissiveIntensity: 0.2, roughness: 0.22 });
  const leds = [];
  for (let i = 0; i < 4; i++) {
    const ly = 1.28 - i * 0.135;
    tube(body, `LED_Bezel_${i}`, mats.innerWell, ctrlX, ly, 0.342, 0.032, 0.012, 'z', 18);
    const lm = i < 3 ? ledActiveMat : ledIdleMat.clone();
    const lMesh = tube(body, `Status_LED_${i}`, lm, ctrlX, ly, 0.348, 0.018, 0.016, 'z', 16);
    leds.push({ mesh: lMesh, mat: lm });
  }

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
  face(body, 'Deck_Badge', badgeMat, ctrlX, 0.68, 0.343, 0.34, 0.17);

  // 实体双层金属倒角 PLAY / PAUSE 琥珀键（带实时可切换播放/暂停雕刻图标）
  box(body, 'Key_Recess', mats.innerWell, ctrlX, 0.40, 0.33, 0.285, 0.175, 0.05, 0.016, 2);
  const playKey = group(body, 'Physical_PlayKey', ctrlX, 0.40, 0.365);
  const playKeyCap = box(playKey, 'KeyCap', mats.accent, 0, 0, 0, 0.245, 0.135, 0.058, 0.022, 3);
  playKeyCap.userData.deckCommand = 'togglePlay';
  const playTex = makeKeyIconTexture(false);
  const pauseTex = makeKeyIconTexture(true);
  const keyIconMat = new T.MeshBasicMaterial({ map: playTex, transparent: true, depthWrite: false });
  const keyIconMesh = face(playKey, 'KeyIcon', keyIconMat, 0, 0, 0.032, 0.16, 0.08);
  keyIconMesh.userData.deckCommand = 'togglePlay';

  // 下方小号副旋钮
  tube(body, 'SubKnob_Base', mats.trim, ctrlX, 0.18, 0.35, 0.068, 0.03, 'z', 28);
  tube(body, 'SubKnob_Cap', mats.chrome, ctrlX, 0.18, 0.378, 0.056, 0.045, 'z', 28);

  // ---- 正面多阶梯圆形光学机芯腔体 ----
  const frontPanelGeo = roundPanel(1.78, 1.98, 0.052, [[0, 0, 0.79]], 0.11);
  frontPanelGeo.rotateX(HALF_PI);
  mesh(body, 'Front_MachinedPanel', frontPanelGeo, mats.chassis, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.07);

  // 深凹圆形腔底 + 3 层 CNC 同心阶梯车削金属环 + 圆周 8 颗微雕定位螺钉
  tube(body, 'Chamber_Back', mats.innerWell, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.18, 0.80, 0.04, 'z', 80);
  torus(body, 'Chamber_Ring1', mats.bevel, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.03, 0.792, 0.024, 'z', 96);
  torus(body, 'Chamber_Ring2', mats.metal, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.02, 0.735, 0.018, 'z', 88);
  torus(body, 'Chamber_Ring3', mats.trim, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.07, 0.682, 0.012, 'z', 72);
  for (let i = 0; i < 8; i++) {
    const a = (i / 8) * TAU + Math.PI / 8;
    cncScrew(body, mats, CHAMBER_X + Math.cos(a) * 0.765, CHAMBER_Y + Math.sin(a) * 0.765, CHAMBER_Z + 0.015, 0.013, 'z');
  }

  // 右侧双镀铬抛光激光导轨 + CNC 拾音头 + 暖琥珀光斑
  for (const sy of [-0.062, 0.062]) {
    tube(body, 'Laser_Rod', mats.chrome, CHAMBER_X + 0.35, CHAMBER_Y + sy, CHAMBER_Z - 0.11, 0.011, 0.56, 'x', 16);
  }
  box(body, 'Laser_Carriage', mats.chassisMid, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.105, 0.145, 0.18, 0.036, 0.012, 2);
  tube(body, 'Laser_LensRing', mats.chrome, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.082, 0.036, 0.012, 'z', 20);
  tube(body, 'Laser_Lens', mats.accentGlow, CHAMBER_X + 0.37, CHAMBER_Y, CHAMBER_Z - 0.075, 0.022, 0.012, 'z', 16);

  // 左侧 CNC 镂空铝制稳压夹臂（呼应 rhine-cabinet-concept/scene.png 工业视觉核心！）
  const arm = group(body, 'Clamp_Bridge', CHAMBER_X - 0.42, CHAMBER_Y, CHAMBER_Z - 0.055);
  box(arm, 'Arm_TopBar', mats.metal, 0, 0.056, 0, 0.66, 0.036, 0.034, 0.008, 2);
  box(arm, 'Arm_BotBar', mats.metal, 0, -0.056, 0, 0.66, 0.036, 0.034, 0.008, 2);
  box(arm, 'Arm_Root', mats.bevel, -0.32, 0, 0.005, 0.11, 0.18, 0.048, 0.012, 2);
  cncScrew(arm, mats, -0.32, 0.05, 0.03, 0.012, 'z');
  cncScrew(arm, mats, -0.32, -0.05, 0.03, 0.012, 'z');

  // 中央精密转轴座 + 琥珀色压环 + 抛光锥形主轴
  tube(body, 'Spindle_Base', mats.chassisMid, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.09, 0.19, 0.09, 'z', 56);
  torus(body, 'Spindle_OuterTrim', mats.chrome, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.04, 0.175, 0.012, 'z', 56);
  torus(body, 'Spindle_AmberSeal', mats.accentGlow, CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.02, 0.118, 0.018, 'z', 48);
  tube(body, 'Spindle_Shaft', mats.chrome, CHAMBER_X, CHAMBER_Y, CHAMBER_Z + 0.018, 0.058, 0.09, 'z', 36, 0.072);

  // 腔体底部 & 左侧细暖琥珀间接光导槽 + 柔和点光源
  const chamberGlowMat = mats.accentGlow.clone();
  chamberGlowMat.emissiveIntensity = 0.55;
  box(body, 'Chamber_BotLight', chamberGlowMat, CHAMBER_X, CHAMBER_Y - 0.75, CHAMBER_Z - 0.08, 0.46, 0.018, 0.022, 0.006, 1);
  box(body, 'Chamber_LeftLight', chamberGlowMat, CHAMBER_X - 0.75, CHAMBER_Y, CHAMBER_Z - 0.08, 0.018, 0.42, 0.022, 0.006, 1);
  const chamberLight = new T.PointLight(0xffcb82, 0.32, 4.2, 2);
  chamberLight.position.set(CHAMBER_X - 0.55, CHAMBER_Y - 0.35, CHAMBER_Z + 0.95);
  body.add(chamberLight);

  // ---- 铰链式厚光学玻璃前门（双阻尼铰链 + 右侧磁吸金属拉手 + 四角 CNC 螺钉） ----
  const doorPivot = group(body, 'Glass_Door_Pivot', CHAMBER_X - 0.86, CHAMBER_Y, CHAMBER_Z + 0.072);
  box(doorPivot, 'Door_Glass', mats.lidGlass, 0.86, 0, 0, 1.70, 1.88, 0.032, 0.018, 2);
  box(doorPivot, 'Door_LeftEdge', mats.bevel, 0.020, 0, 0, 0.040, 1.88, 0.042, 0.012, 2);
  box(doorPivot, 'Door_RightEdge', mats.bevel, 1.70, 0, 0, 0.040, 1.88, 0.042, 0.012, 2);
  box(doorPivot, 'Door_TopEdge', mats.bevel, 0.86, 0.920, 0, 1.72, 0.040, 0.042, 0.012, 2);
  box(doorPivot, 'Door_BotEdge', mats.bevel, 0.86, -0.920, 0, 1.72, 0.040, 0.042, 0.012, 2);
  // 左侧双 CNC 阻尼金属铰链
  for (const hy of [-0.62, 0.62]) {
    tube(doorPivot, 'Door_HingeBarrel', mats.chrome, 0, hy, -0.012, 0.028, 0.18, 'y', 20);
    box(doorPivot, 'Door_HingeLeaf', mats.metal, 0.055, hy, -0.004, 0.09, 0.14, 0.022, 0.006, 1);
  }
  // 右侧金属磁吸拉耳
  box(doorPivot, 'Door_LatchTab', mats.chrome, 1.725, 0, 0.015, 0.032, 0.24, 0.038, 0.008, 2);
  cncScrew(doorPivot, mats, 1.59, 0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 1.59, -0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 0.13, 0.82, 0.020, 0.021, 'z');
  cncScrew(doorPivot, mats, 0.13, -0.82, 0.020, 0.021, 'z');

  // ---- 真实中空虹彩光学圆盘 ----
  const disc = group(body, 'Optical_Disc', CHAMBER_X, CHAMBER_Y, CHAMBER_Z - 0.008);
  const discSpinGroup = group(disc, 'Optical_Disc_Spinner');

  // 外圈金属虹彩衍射环（0.560–0.665）
  const outerRingGeo = createAnnulusFaceGeometry(0.560, 0.665, 112);
  mesh(discSpinGroup, 'Disc_SilverRing', outerRingGeo, mats.discSilver, 0, 0, 0.008);
  // 居中封面印刷区（0.152–0.562，真实镂空中心孔！）
  const discArtMat = new T.MeshStandardMaterial({ color: 0xffffff, roughness: 0.30, metalness: 0.06 });
  const discArtGeo = createAnnulusFaceGeometry(0.152, 0.562, 112);
  const discFace = mesh(discSpinGroup, 'Disc_PrintedArt', discArtGeo, discArtMat, 0, 0, 0.0095);
  // 内透明夹紧环（0.088–0.154）
  const clampGeo = createAnnulusFaceGeometry(0.088, 0.154, 72);
  mesh(discSpinGroup, 'Disc_ClampRing', clampGeo, mats.discClear, 0, 0, 0.008);
  // 背面金属读出层
  const backGeo = createAnnulusFaceGeometry(0.088, 0.665, 80);
  backGeo.rotateY(Math.PI);
  mesh(discSpinGroup, 'Disc_ReadoutBack', backGeo, mats.discSilver, 0, 0, -0.008);
  // 激光切割亮边与高光中空孔环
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
