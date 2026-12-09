import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/playback/audio_format.dart';

void main() {
  test('lossless files show bit depth and sample rate', () {
    final hiRes = Track(const {
      'id': '1',
      'suffix': 'flac',
      'bitDepth': 24,
      'samplingRate': 96000,
    });
    expect(describeFormat(hiRes), (codec: 'FLAC', quality: '24/96'));
    final cd = Track(const {
      'id': '2',
      'suffix': 'flac',
      'samplingRate': 44100,
    });
    expect(describeFormat(cd), (codec: 'FLAC', quality: '44.1 kHz'));
  });

  test('lossy files show their bit rate', () {
    expect(
      describeFormat(Track(const {'id': '1', 'suffix': 'mp3', 'bitRate': 320})),
      (codec: 'MP3', quality: '320 kbps'),
    );
    expect(describeFormat(Track(const {'id': '1', 'suffix': 'ogg'})), (
      codec: 'OGG',
      quality: null,
    ));
  });

  test('a transcoded stream shows its own format', () {
    final track = Track(const {
      'id': '1',
      'suffix': 'flac',
      'samplingRate': 44100,
    });
    expect(describeFormat(track, format: 'opus', maxBitRate: 128), (
      codec: 'OPUS',
      quality: '128 kbps',
    ));
    // A downloaded file in the original format, as its extension tells.
    expect(describeFormat(track, format: 'flac'), (
      codec: 'FLAC',
      quality: '44.1 kHz',
    ));
  });

  test('a row describes the downloaded file, transcoded or not, and else '
      'the file on the server', () {
    final track = Track(const {
      'id': '1',
      'suffix': 'flac',
      'bitDepth': 24,
      'samplingRate': 96000,
      'duration': 200,
    });
    expect(formatLabel(describeStoredFormat(track)), 'FLAC 24/96');
    expect(
      formatLabel(
        describeStoredFormat(track, downloadPath: '/music/01 Song.flac'),
      ),
      'FLAC 24/96',
    );
    // 8 MB over 200 seconds is 320 kbit/s.
    expect(
      formatLabel(
        describeStoredFormat(
          track,
          downloadPath: '/music/01 Song.mp3',
          downloadSize: 8000000,
        ),
      ),
      'MP3 320 kbps',
    );
    expect(
      formatLabel(describeFormat(Track(const {'id': '2', 'suffix': 'opus'}))),
      'OPUS',
    );
  });
}
