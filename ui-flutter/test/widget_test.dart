import 'package:flutter_test/flutter_test.dart';
import 'package:celeste_ui/models/library_models.dart';

void main() {
  test('TrackItem quality badge formats Hi-Res FLAC cleanly', () {
    final track = TrackItem.fromJson({
      'id': 't1',
      'title': '北京故事',
      'artist': '崔健',
      'album': '红旗下的蛋',
      'duration': 301.0,
      'codec': 'flac',
      'bits': 24,
      'sampleRate': 96000,
    });
    expect(track.qualityBadge, 'FLAC · 24-bit/96kHz');
  });
}
