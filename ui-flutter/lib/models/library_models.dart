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
    );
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
