class TrackItem {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final double duration;
  final int trackNumber;
  final int year;
  final String genre;
  final String filePath;
  final String codec;
  final int bits;
  final int sampleRate;
  final int bitrate;
  final bool isFavorite;

  const TrackItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.duration,
    required this.trackNumber,
    required this.year,
    required this.genre,
    required this.filePath,
    required this.codec,
    required this.bits,
    required this.sampleRate,
    required this.bitrate,
    this.isFavorite = false,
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
      year: (j['year'] as num?)?.toInt() ?? 0,
      genre: (j['genre'] ?? '').toString(),
      filePath: (j['filePath'] ?? '').toString(),
      codec: (j['codec'] ?? '').toString(),
      bits: (j['bits'] as num?)?.toInt() ?? 0,
      sampleRate: (j['sampleRate'] as num?)?.toInt() ?? 0,
      bitrate: (j['bitrate'] as num?)?.toInt() ?? 0,
      isFavorite: j['isFavorite'] == true || j['favorite'] == true,
    );
  }

  String get displayArtist => albumArtist.isNotEmpty ? albumArtist : artist;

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
      final khzStr = khz == khz.roundToDouble() ? '${khz.toInt()}' : khz.toStringAsFixed(1);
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
  final String name;
  final String artist;
  final int year;
  final String coverTrackId;
  final List<TrackItem> tracks;

  const AlbumGroup({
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
  });

  factory LivePlaybackState.fromSnapshot(Map<String, dynamic> s) {
    final track = s['track'] is Map ? Map<String, dynamic>.from(s['track'] as Map) : const <String, dynamic>{};
    return LivePlaybackState(
      isPlaying: s['isPlaying'] == true || s['playing'] == true,
      title: (s['title'] ?? track['title'] ?? '').toString(),
      artist: (s['artist'] ?? track['artist'] ?? '').toString(),
      album: (s['album'] ?? track['album'] ?? '').toString(),
      trackId: (s['trackId'] ?? track['id'] ?? '').toString(),
      positionSeconds: ((s['positionSeconds'] ?? s['position'] ?? 0) as num).toDouble(),
      durationSeconds: ((s['durationSeconds'] ?? s['duration'] ?? 0) as num).toDouble(),
      volume: ((s['volume'] ?? 100) as num).toDouble(),
      isFavorite: s['isFavorite'] == true || s['favorite'] == true,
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
