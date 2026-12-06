// 将 CelesteShell 真实曲库数据整理为三层唱片室所需的稳定结构。
// 关键保证：
// 1. 稳定身份（artistId / albumId），绝不拿数组下标当业务身份。
// 2. 完整保留专辑全部曲目与碟号/曲号顺序（不再截断前 12 首）。
// 3. 提供稳定的多维排序与中英文首字母索引。

const zhCollator = new Intl.Collator('zh-Hans-CN', { numeric: true, sensitivity: 'base' });
const PINYIN_ANCHORS = [
  ['A', '阿'], ['B', '八'], ['C', '嚓'], ['D', '哒'], ['E', '妸'], ['F', '发'],
  ['G', '旮'], ['H', '哈'], ['J', '讥'], ['K', '咔'], ['L', '垃'], ['M', '妈'],
  ['N', '拿'], ['O', '噢'], ['P', '啪'], ['Q', '期'], ['R', '然'], ['S', '撒'],
  ['T', '塌'], ['W', '挖'], ['X', '昔'], ['Y', '压'], ['Z', '匝'],
];

function hashOf(str) {
  let h = 2166136261;
  const s = String(str || '');
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return Math.abs(h);
}

// 侧脊低饱和建筑纸/金属色（克制的莫兰迪暖灰/石板/陶土色系，避免廉价粉绿）
const SPINE_PALETTE = [
  '#7d7568', '#636d73', '#8c7862', '#5b636b', '#7a6864',
  '#6c7369', '#8a8072', '#5f6b6e', '#7c6e5c', '#6a656e',
  '#847668', '#5e6661',
];

function spineTint(key) {
  return SPINE_PALETTE[hashOf(key) % SPINE_PALETTE.length];
}

function upgradeCoverUrl(rawUrl, fallbackTrack) {
  let url = String(rawUrl || '').trim();
  if (!url && fallbackTrack?.coverUrl) url = String(fallbackTrack.coverUrl).trim();
  if (!url) return null;
  if (url.includes('celeste-cover.internal/cover/')) {
    if (url.includes('size=')) return url.replace(/size=\d+/i, 'size=480');
    return url + (url.includes('?') ? '&' : '?') + 'size=480';
  }
  return url;
}

export function avatarUrl(name) {
  return 'https://celeste-cover.internal/avatar/' + encodeURIComponent(String(name || '').trim());
}

export function normalizeArtistKey(name) {
  const cleaned = String(name || '').trim();
  return cleaned ? cleaned.toLowerCase() : '__unknown_album_artist__';
}

export function artistInitial(name) {
  const s = String(name || '').trim();
  if (!s) return '#';
  const ch = s[0];
  if (/[A-Za-z]/.test(ch)) return ch.toUpperCase();
  if (/[0-9]/.test(ch)) return '#';
  // 使用中文拼音序锚点做近似首字母分桶
  if (/[\u4e00-\u9fff]/.test(ch)) {
    let letter = 'A';
    for (const [k, anchor] of PINYIN_ANCHORS) {
      if (zhCollator.compare(ch, anchor) >= 0) letter = k;
      else break;
    }
    return letter;
  }
  return '#';
}

export function sortAlbums(albums, key = 'year', ascending = true) {
  const dir = ascending ? 1 : -1;
  return [...albums].sort((a, b) => {
    let cmp = 0;
    if (key === 'year') {
      const ya = Number.isFinite(a.year) && a.year > 0 ? a.year : null;
      const yb = Number.isFinite(b.year) && b.year > 0 ? b.year : null;
      if (ya === null && yb === null) cmp = 0;
      else if (ya === null) return 1;      // 缺年份始终靠后
      else if (yb === null) return -1;
      else cmp = (ya - yb) * dir;
    } else if (key === 'tracks') {
      cmp = ((a.tracks || 0) - (b.tracks || 0)) * dir;
    } else if (key === 'title') {
      cmp = zhCollator.compare(String(a.title || ''), String(b.title || '')) * dir;
    }
    if (cmp !== 0) return cmp;
    const titleCmp = zhCollator.compare(String(a.title || ''), String(b.title || ''));
    if (titleCmp !== 0) return titleCmp;
    return String(a.albumId || '').localeCompare(String(b.albumId || ''));
  });
}

function resolveAlbumArtist(al, tracks) {
  const direct = String(al.albumArtist || al.artist || '').trim();
  if (direct) return direct;
  for (const t of tracks) {
    const candidate = String(t.albumArtist || t.artist || '').trim();
    if (candidate) return candidate;
  }
  return '未知专辑艺术家';
}

export function buildRoomData(shell) {
  const albums = shell.getAlbums?.() || [];
  const lib = shell.getLibrary?.() || [];
  const byId = new Map();
  for (const t of lib) {
    if (t && t.id != null) byId.set(String(t.id), t);
  }

  const map = new Map();
  let seq = 0;

  for (const al of albums) {
    const rawIds = Array.isArray(al.trackIds) ? al.trackIds : [];
    // 严格遵守来源过滤：只保留当前可见曲库里的曲目 ID（若 byId 非空）
    const filteredIds = byId.size
      ? rawIds.filter(id => byId.has(String(id)))
      : rawIds;
    const effectiveIds = filteredIds.length ? filteredIds : rawIds;
    const tracks = effectiveIds.map(id => byId.get(String(id))).filter(Boolean);

    const artistName = resolveAlbumArtist(al, tracks);
    const artistId = normalizeArtistKey(artistName);
    let artistEntry = map.get(artistId);
    if (!artistEntry) {
      artistEntry = {
        artistId,
        name: artistName,
        initial: artistInitial(artistName),
        avatar: avatarUrl(artistName),
        tint: spineTint(artistId),
        albums: [],
      };
      map.set(artistId, artistEntry);
    }

    const albumId = al.id != null && String(al.id).trim()
      ? String(al.id)
      : `${artistId}::${String(al.title || 'untitled').trim()}::${seq++}`;

    const yearVal = Number(al.year);
    const year = Number.isFinite(yearVal) && yearVal > 0 ? Math.trunc(yearVal) : null;

    const list = tracks.length
      ? tracks.map((t, idx) => ({
          id: String(t.id),
          t: String(t.title || '未命名曲目'),
          artist: String(t.artist || artistName),
          s: Math.max(0, Math.round(Number(t.duration ?? t.durationSeconds ?? 0) || 0)),
          disc: Math.max(1, Math.trunc(Number(t.discNumber ?? t.disc ?? 1) || 1)),
          trackNo: Math.max(1, Math.trunc(Number(t.trackNumber ?? t.track ?? (idx + 1)) || (idx + 1))),
        }))
      : effectiveIds.map((id, idx) => ({
          id: String(id),
          t: `曲目 ${String(idx + 1).padStart(2, '0')}`,
          artist: artistName,
          s: 0,
          disc: 1,
          trackNo: idx + 1,
        }));

    const totalDur = Number(al.duration) > 0
      ? Math.round(Number(al.duration))
      : list.reduce((acc, item) => acc + item.s, 0);

    const fallbackTrack = tracks.find(t => t.coverUrl) || tracks[0] || null;
    artistEntry.albums.push({
      albumId,
      artistId,
      title: String(al.title || '未知专辑').trim() || '未知专辑',
      year,
      cover: upgradeCoverUrl(al.coverUrl, fallbackTrack),
      tracks: list.length || Number(al.trackCount) || effectiveIds.length,
      dur: totalDur,
      list,
      tint: spineTint(albumId + ':' + (al.title || '')),
      trackIds: effectiveIds.map(id => String(id)),
    });
  }

  const artists = [...map.values()];
  artists.forEach(a => {
    a.albums = sortAlbums(a.albums, 'year', true);
  });
  artists.sort((a, b) => zhCollator.compare(a.name, b.name));

  const albumCount = artists.reduce((sum, a) => sum + a.albums.length, 0);
  return { artists, albumCount };
}
