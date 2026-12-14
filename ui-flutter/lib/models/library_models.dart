class TrackItem {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final double duration;
  final int trackNumber;
  final int discNumber;
  final int year;
  final String genre;
  final String filePath;
  final String codec;
  final int bits;
  final int sampleRate;
  final int bitrate;
  final bool isFavorite;
  final int rating;
  final int playCount;
  final String lastPlayedUtc;
  final String sourceName;

  const TrackItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.duration,
    required this.trackNumber,
    this.discNumber = 0,
    required this.year,
    required this.genre,
    required this.filePath,
    required this.codec,
    required this.bits,
    required this.sampleRate,
    required this.bitrate,
    this.isFavorite = false,
    this.rating = 0,
    this.playCount = 0,
    this.lastPlayedUtc = '',
    this.sourceName = '',
  });

  factory TrackItem.fromJson(Map<String, dynamic> j) {
    return TrackItem(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? '未知曲目').toString(),
      artist: (j['artist'] ?? '未知艺术家').toString(),
      album: (j['album'] ?? '未知专辑').toString(),
      albumArtist: (j['albumArtist'] ?? '').toString(),
      duration: (j['duration'] as num?)?.toDouble() ?? 0.0,
      trackNumber: (j['trackNumber'] as num?)?.toInt() ?? 0,
      discNumber: (j['discNumber'] as num?)?.toInt() ??
          (j['disc'] as num?)?.toInt() ??
          0,
      year: (j['year'] as num?)?.toInt() ?? 0,
      genre: (j['genre'] ?? '').toString(),
      filePath: (j['filePath'] ?? '').toString(),
      codec: (j['codec'] ?? '').toString(),
      bits: (j['bits'] as num?)?.toInt() ?? 0,
      sampleRate: (j['sampleRate'] as num?)?.toInt() ?? 0,
      bitrate: (j['bitrate'] as num?)?.toInt() ?? 0,
      isFavorite: j['isFavorite'] == true || j['favorite'] == true,
      rating: (j['rating'] as num?)?.toInt() ?? 0,
      playCount: (j['playCount'] as num?)?.toInt() ?? 0,
      lastPlayedUtc: (j['lastPlayedUtc'] ?? '').toString(),
      sourceName: (j['sourceName'] ?? '').toString(),
    );
  }

  String get displayArtist => albumArtist.isNotEmpty ? albumArtist : artist;

  static const _losslessCodecs = {
    'FLAC',
    'WAV',
    'ALAC',
    'APE',
    'TTA',
    'WV',
    'WAVPACK',
    'AIFF',
    'AIF',
    'PCM'
  };
  static const _lossyCodecs = {
    'MP3',
    'AAC',
    'OGG',
    'VORBIS',
    'OPUS',
    'WMA',
    'MPC',
  };

  String get effectiveCodec {
    final trimmed = codec.trim().toUpperCase();
    if (trimmed.isNotEmpty) return trimmed;
    final path = filePath.trim();
    if (path.isEmpty) return '';
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot + 1 >= path.length) return '';
    final ext = path.substring(dot + 1).trim().toUpperCase();
    if (ext.contains('\\') || ext.contains('/') || ext.length > 8) return '';
    return ext;
  }

  bool get isDsd {
    final upper = effectiveCodec;
    return upper.contains('DSD') ||
        upper.contains('DSF') ||
        upper.contains('DFF') ||
        sampleRate >= 2822400;
  }

  bool get isLossless => isDsd || _losslessCodecs.contains(effectiveCodec);

  /// 严格 JAS Hi-Res Audio 行业标准：DSD，或无损编码且位深 ≥ 24-bit 且采样率 ≥ 96 kHz。
  bool get isHiRes =>
      isDsd || (isLossless && bits >= 24 && sampleRate >= 96000);

  String get qualityTier {
    if (isDsd) return 'DSD 母带';
    if (isHiRes) return 'Hi-Res 无损';
    if (isLossless && bits >= 24) return '24-bit 无损';
    if (isLossless && bits > 0 && bits <= 16) return 'CD 无损';
    if (isLossless) return '无损（待读取规格）';
    if (_lossyCodecs.contains(effectiveCodec)) return '有损音频';
    return '待读取规格';
  }

  String get sampleRateLabel {
    if (isDsd) return 'DSD';
    if (sampleRate < 1000) return '未知采样率';
    final khz = sampleRate / 1000.0;
    final khzStr =
        khz == khz.roundToDouble() ? '${khz.toInt()}' : khz.toStringAsFixed(1);
    return '$khzStr kHz';
  }

  String get qualityBadge {
    final parts = <String>[];
    if (codec.isNotEmpty) parts.add(codec.toUpperCase());
    if (bits > 0 && sampleRate > 0) {
      final khz = (sampleRate / 1000.0);
      final khzStr = khz == khz.roundToDouble()
          ? '${khz.toInt()}kHz'
          : '${khz.toStringAsFixed(1)}kHz';
      parts.add('$bits-bit/$khzStr');
    } else if (bitrate > 0) {
      parts.add('${bitrate}kbps');
    }
    return parts.join(' · ');
  }

  String get compactQuality {
    final parts = <String>[];
    if (codec.isNotEmpty) parts.add(codec.toUpperCase());
    if (bits > 0 && sampleRate > 0) {
      final khz = sampleRate / 1000.0;
      final khzStr = khz == khz.roundToDouble()
          ? '${khz.toInt()}'
          : khz.toStringAsFixed(1);
      parts.add('$bits/$khzStr');
    }
    return parts.join(' · ');
  }

  String get folderPath {
    if (filePath.isEmpty) return '本地音乐';
    final normalized = filePath.replaceAll('/', '\\');
    final idx = normalized.lastIndexOf('\\');
    if (idx <= 0) return '本地音乐';
    return normalized.substring(0, idx);
  }
}

class AlbumGroup {
  final String id;
  final String name;
  final String artist;
  final int year;
  final String coverTrackId;
  final List<TrackItem> tracks;

  const AlbumGroup({
    this.id = '',
    required this.name,
    required this.artist,
    required this.year,
    required this.coverTrackId,
    required this.tracks,
  });

  double get totalDuration => tracks.fold(0.0, (sum, t) => sum + t.duration);

  String get primaryGenre {
    for (final t in tracks) {
      if (t.genre.trim().isNotEmpty) return t.genre.trim();
    }
    return '';
  }

  String get metaSummary {
    final parts = <String>[fmtDuration(totalDuration)];
    if (year > 0) parts.add('$year');
    if (tracks.isNotEmpty && tracks.first.compactQuality.isNotEmpty) {
      parts.add(tracks.first.compactQuality);
    }
    return parts.join(' · ');
  }
}

/// 通用曲目/专辑子集分组：评分、音质、格式、采样率、年代、来源等多维分类共用。
class TrackBucketGroup {
  final String id;
  final String name;
  final String subtitle;
  final String coverTrackId;
  final List<TrackItem> tracks;
  final List<AlbumGroup> albums;

  const TrackBucketGroup({
    required this.id,
    required this.name,
    this.subtitle = '',
    required this.coverTrackId,
    required this.tracks,
    this.albums = const [],
  });
}

/// 专辑内曲目统一排序：先碟号、再音轨号、最后标题，彻底解决多碟套装交错。
int compareAlbumTracks(TrackItem a, TrackItem b) {
  final disc = a.discNumber.compareTo(b.discNumber);
  if (disc != 0) return disc;
  final track = a.trackNumber.compareTo(b.trackNumber);
  if (track != 0) return track;
  return a.title.toLowerCase().compareTo(b.title.toLowerCase());
}

/// 取整张专辑中出现次数最多的非空名字；全部为空时返回空串。
String _dominantName(Iterable<String> values) {
  final counts = <String, int>{};
  for (final raw in values) {
    final name = raw.trim();
    if (name.isEmpty) continue;
    counts[name] = (counts[name] ?? 0) + 1;
  }
  if (counts.isEmpty) return '';
  var best = '';
  var bestCount = 0;
  for (final entry in counts.entries) {
    if (entry.value > bestCount) {
      best = entry.key;
      bestCount = entry.value;
    }
  }
  return best;
}

String _fallbackAlbumArtist(List<TrackItem> tracks) {
  final albumArtist = _dominantName(tracks.map((t) => t.albumArtist));
  if (albumArtist.isNotEmpty) return albumArtist;
  final trackArtist = _dominantName(tracks.map((t) => t.artist));
  return trackArtist.isNotEmpty ? trackArtist : '未知艺术家';
}

/// 专辑分组：优先消费后台 `library` 返回的真实 `albums` 分组（WebAlbumEntry），
/// 未提供时回退到本地 `(album, canonicalArtist)` 复合键分组，
/// 同名不同艺术家 / 多来源专辑不会被错误合并。
List<AlbumGroup> buildAlbumGroups(
  List<TrackItem> tracks, {
  List<Map<String, dynamic>> backendAlbums = const [],
}) {
  if (backendAlbums.isNotEmpty) {
    final trackById = {for (final t in tracks) t.id: t};
    final groups = <AlbumGroup>[];
    for (final raw in backendAlbums) {
      final ids =
          (raw['trackIds'] as List? ?? const []).map((e) => e.toString());
      final list = ids
          .map((id) => trackById[id])
          .whereType<TrackItem>()
          .toList()
        ..sort(compareAlbumTracks);
      if (list.isEmpty) continue;
      final name = (raw['title'] ?? '').toString().trim();
      final artist = (raw['artist'] ?? '').toString().trim();
      final year = (raw['year'] as num?)?.toInt() ?? 0;
      final coverTrack = list.firstWhere(
        (t) => t.id.trim().isNotEmpty,
        orElse: () => list.first,
      );
      groups.add(AlbumGroup(
        id: (raw['id'] ?? '').toString(),
        name: name.isEmpty ? '未知专辑' : name,
        artist: artist.isEmpty ? _fallbackAlbumArtist(list) : artist,
        year: year > 0
            ? year
            : list.map((t) => t.year).firstWhere((y) => y > 0, orElse: () => 0),
        coverTrackId: coverTrack.id,
        tracks: list,
      ));
    }
    if (groups.isNotEmpty) return groups;
  }

  final albumMap = <String, List<TrackItem>>{};
  for (final t in tracks) {
    final albumKey =
        t.album.trim().isEmpty ? '未知专辑' : t.album.trim().toLowerCase();
    final artistKey = t.displayArtist.trim().toLowerCase();
    albumMap.putIfAbsent('$albumKey\u0000$artistKey', () => []).add(t);
  }
  return albumMap.entries.map((e) {
    final list = e.value..sort(compareAlbumTracks);
    final first = list.first;
    final coverTrack = list.firstWhere(
      (t) => t.id.trim().isNotEmpty,
      orElse: () => first,
    );
    return AlbumGroup(
      name: first.album.trim().isEmpty ? '未知专辑' : first.album.trim(),
      artist: _fallbackAlbumArtist(list),
      year: list.map((t) => t.year).firstWhere((y) => y > 0, orElse: () => 0),
      coverTrackId: coverTrack.id,
      tracks: list,
    );
  }).toList();
}

class ArtistGroup {
  final String name;
  final String coverTrackId;
  final List<AlbumGroup> albums;
  final List<TrackItem> tracks;

  const ArtistGroup({
    required this.name,
    required this.coverTrackId,
    required this.albums,
    required this.tracks,
  });

  double get totalDuration => tracks.fold(0.0, (sum, t) => sum + t.duration);

  List<String> get genres {
    final set = <String>{};
    for (final t in tracks) {
      for (final g in t.genre.split(RegExp(r'[;,/]'))) {
        final trimmed = g.trim();
        if (trimmed.isNotEmpty) set.add(trimmed);
      }
    }
    return set.toList()..sort();
  }
}

class GenreGroup {
  final String name;
  final List<String> coverTrackIds;
  final List<AlbumGroup> albums;
  final List<TrackItem> tracks;

  const GenreGroup({
    required this.name,
    required this.coverTrackIds,
    required this.albums,
    required this.tracks,
  });
}

class YearGroup {
  final int year;
  final String coverTrackId;
  final List<AlbumGroup> albums;
  final List<TrackItem> tracks;

  const YearGroup({
    required this.year,
    required this.coverTrackId,
    required this.albums,
    required this.tracks,
  });
}

class FolderGroup {
  final String path;
  final String displayName;
  final String coverTrackId;
  final List<TrackItem> tracks;

  const FolderGroup({
    required this.path,
    required this.displayName,
    required this.coverTrackId,
    required this.tracks,
  });
}

class LivePlaybackState {
  final bool isPlaying;
  final String title;
  final String artist;
  final String album;
  final String trackId;
  final double positionSeconds;
  final double durationSeconds;
  final double volume;
  final bool isFavorite;
  final String playbackOrder;
  final bool shuffle;
  final bool repeat;

  const LivePlaybackState({
    this.isPlaying = false,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.trackId = '',
    this.positionSeconds = 0,
    this.durationSeconds = 0,
    this.volume = 100,
    this.isFavorite = false,
    this.playbackOrder = 'Sequential',
    this.shuffle = false,
    this.repeat = false,
  });

  factory LivePlaybackState.fromSnapshot(Map<String, dynamic> s) {
    final track = s['track'] is Map
        ? Map<String, dynamic>.from(s['track'] as Map)
        : const <String, dynamic>{};
    final order = (s['playbackOrder'] ?? 'Sequential').toString();
    return LivePlaybackState(
      isPlaying: s['isPlaying'] == true || s['playing'] == true,
      title: (s['title'] ?? track['title'] ?? '').toString(),
      artist: (s['artist'] ?? track['artist'] ?? '').toString(),
      album: (s['album'] ?? track['album'] ?? '').toString(),
      trackId: (s['trackId'] ?? track['id'] ?? '').toString(),
      positionSeconds:
          ((s['positionSeconds'] ?? s['position'] ?? 0) as num).toDouble(),
      durationSeconds:
          ((s['durationSeconds'] ?? s['duration'] ?? 0) as num).toDouble(),
      volume: ((s['volume'] ?? 100) as num).toDouble(),
      isFavorite: s['isFavorite'] == true || s['favorite'] == true,
      playbackOrder: order,
      shuffle: s['shuffle'] == true || order == 'Random',
      repeat:
          s['repeat'] == true || order == 'ListLoop' || order == 'TrackLoop',
    );
  }

  double get progress => durationSeconds > 0
      ? (positionSeconds / durationSeconds).clamp(0.0, 1.0)
      : 0.0;
}

String fmtDuration(double sec) {
  if (sec <= 0 || !sec.isFinite) return '00:00';
  final total = sec.round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
