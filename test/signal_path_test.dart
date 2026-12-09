import 'package:flutter_test/flutter_test.dart';
import 'package:puffer/core/audio_output.dart';
import 'package:puffer/data/music_assistant/ma_models.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/playback/audio_format.dart';
import 'package:puffer/playback/replay_gain.dart';
import 'package:puffer/playback/signal_path.dart';
import 'package:puffer/sendspin/session.dart' show AudioFormat;

final _flac = Track({
  'id': 't1',
  'title': 'Song',
  'suffix': 'flac',
  'samplingRate': 96000,
  'bitDepth': 24,
  'replayGain': {'trackGain': -6.0, 'trackPeak': 0.9},
});

const Delivery _original = (
  source: PlayingSource.stream,
  format: null,
  maxBitRate: null,
  size: null,
);

/// A queue item as Music Assistant sends it once the song plays, with the stream details its models describe: a FLAC file read at 24/96, normalised from −9.5 to −17 LUFS, with an equaliser on the kitchen player and FLAC 24/48 sent to it.
final _playing = MaQueueItem({
  'queue_item_id': 'q1',
  'name': 'Song',
  'streamdetails': {
    'provider': 'opensubsonic',
    'item_id': 't1',
    'audio_format': {
      'content_type': 'flac',
      'sample_rate': 96000,
      'bit_depth': 24,
      'channels': 2,
    },
    'loudness': -9.5,
    'target_loudness': -17,
    'volume_normalization_mode': 'fixed_gain',
    'dsp': {
      'kitchen': {
        'state': 'enabled',
        'is_leader': true,
        'input_gain': 0,
        'output_gain': -2.0,
        'filters': [
          {'type': 'parametric_eq', 'enabled': true},
          {'type': 'tone_control', 'enabled': false},
        ],
        'output_format': {
          'content_type': 'flac',
          'sample_rate': 48000,
          'bit_depth': 24,
          'channels': 2,
        },
      },
    },
  },
});

void main() {
  group('formatting', () {
    test('rates, gains and formats', () {
      expect(kilohertz(44100), '44.1 kHz');
      expect(kilohertz(96000), '96 kHz');
      expect(decibels(-4.24), '−4.2 dB');
      expect(decibels(1.5), '+1.5 dB');
      expect(decibels(-0.01), '0.0 dB');
      // The badges read as those of the player.
      expect(badgeText('flac', sampleRate: 96000, bitDepth: 24), 'FLAC 24/96');
      expect(badgeText('mp3', sampleRate: 44100, bitRate: 320), 'MP3 320 kbps');
      expect(badgeText('pcm_s16le', bitDepth: 16), 'PCM 16 bit');
    });
  });

  group('on this device', () {
    SignalPath path({
      Delivery delivery = _original,
      ReplayGainMode gain = ReplayGainMode.off,
      int crossfade = 0,
      OutputDevice? device,
      Track? track,
    }) => localSignalPath(
      track: track ?? _flac,
      delivery: delivery,
      replayGain: gain,
      crossfadeSeconds: crossfade,
      player: 'AVPlayer',
      device: device,
    );

    test('an untouched file to a wired DAC at its own rate is bit-perfect', () {
      final p = path(
        device: const OutputDevice(
          OutputKind.usb,
          name: 'Scarlett 2i2',
          sampleRate: 96000,
        ),
      );
      expect([
        for (final s in p.stages) s.mark,
      ], everyElement(StageMark.intact));
      expect(p.verdict, PathVerdict.bitPerfect);
      expect(p.stages.last.detail, 'Scarlett 2i2');
      expect(p.stages.last.note, 'USB audio');
      expect(p.stages.last.badge, '96 kHz');
      expect(p.stages.first.detail, 'File on the server');
      expect(p.stages.first.badge, 'FLAC 24/96');
    });

    test('a device that does not give its rate leaves the path lossless, not bit-perfect', () {
      final p = path(device: const OutputDevice(OutputKind.speaker));
      expect(p.stages.last.mark, StageMark.unknown);
      expect(p.stages.last.detail, 'Speaker of this device');
      expect(p.verdict, PathVerdict.lossless);
    });

    test('ReplayGain, a fade and resampling adjust the sound', () {
      final p = path(
        gain: ReplayGainMode.track,
        crossfade: 6,
        device: const OutputDevice(OutputKind.wired, sampleRate: 48000),
      );
      final gain = p.stages[2];
      expect(gain.detail, 'ReplayGain Track: −6.0 dB');
      expect(gain.mark, StageMark.adjusted);
      expect(p.stages[3].detail, '6 s between songs of different albums');
      expect(p.stages.last.note, contains('Resampled to 48 kHz'));
      expect(p.verdict, PathVerdict.adjusted);
    });

    test('a lossy transcode and Bluetooth are lossy', () {
      final p = path(
        delivery: (
          source: PlayingSource.stream,
          format: 'opus',
          maxBitRate: 128,
          size: null,
        ),
        device: const OutputDevice(OutputKind.bluetooth, name: 'AirPods Pro'),
      );
      expect(p.stages[1].detail, 'Transcoded by the server');
      expect(p.stages[1].badge, 'OPUS 128 kbps');
      expect(p.stages[1].mark, StageMark.lossy);
      expect(p.stages.last.mark, StageMark.lossy);
      expect(p.stages.last.note, contains('Bluetooth encodes the sound again'));
      expect(p.verdict, PathVerdict.lossy);
    });

    test('an MP3 is lossy from the source', () {
      final mp3 = Track({
        'id': 'm',
        'title': 'M',
        'suffix': 'mp3',
        'bitRate': 320,
      });
      expect(path(track: mp3).stages.first.mark, StageMark.lossy);
    });

    test('the output mpv reports names its device and format', () {
      final device = OutputDevice.fromMpv({
        'device': 'pipewire/alsa_output.usb-Topping_E30',
        'description': 'Topping E30',
        'samplerate': '96000',
        'format': 's24',
      });
      expect(device.name, 'Topping E30');
      expect(device.bitDepth, 24);
      final auto = OutputDevice.fromMpv({
        'device': 'auto',
        'samplerate': '48000',
        'format': 'floatp',
      });
      expect(auto.kind, OutputKind.systemDefault);
      expect(auto.bitDepth, isNull);
    });
  });

  group('on a Music Assistant speaker', () {
    final kitchen = MaPlayer({
      'player_id': 'kitchen',
      'name': 'Kitchen',
      'provider': 'airplay--x1',
    });

    test('reads the stream details of Music Assistant', () {
      final p = speakerSignalPath(
        track: _flac,
        item: _playing,
        player: kitchen,
        playerId: 'kitchen',
        viaProvider: true,
      );
      expect(
        [for (final s in p.stages) s.title],
        ['Source', 'Music Assistant', 'Normalisation', 'DSP', 'Output'],
      );
      expect(p.stages[1].note, isNull);
      expect(p.stages[1].badge, 'FLAC 24/96');
      expect(p.stages[2].detail, '−7.5 dB');
      expect(p.stages[2].note, 'Measured −9.5 LUFS, target −17.0 LUFS');
      expect(p.stages[3].detail, 'Parametric equaliser · Gain −2.0 dB');
      expect(p.stages[4].detail, 'Kitchen · AirPlay');
      expect(p.stages[4].badge, 'FLAC 24/48');
      expect(p.stages[4].note, 'Resampled to 48 kHz');
      expect(p.verdict, PathVerdict.adjusted);
    });

    test(
      'before Music Assistant has started the song, its stages are unknown',
      () {
        final p = speakerSignalPath(
          track: _flac,
          item: MaQueueItem({'queue_item_id': 'q1', 'name': 'Song'}),
          player: kitchen,
          playerId: 'kitchen',
          viaProvider: false,
        );
        expect(p.stages[1].detail, 'Reads the Subsonic stream');
        expect(
          p.stages[1].note,
          'Music Assistant gives the details once the song plays',
        );
        expect(p.stages[1].mark, StageMark.unknown);
        expect(p.stages.last.mark, StageMark.unknown);
        expect(p.verdict, PathVerdict.lossless);
      },
    );

    test(
      'on this phone, Sendspin brings the stream and the phone plays it',
      () {
        final p = speakerSignalPath(
          track: _flac,
          item: _playing,
          playerId: 'kitchen',
          viaProvider: true,
          thisPhone: true,
          sendspin: const AudioFormat(
            codec: 'pcm',
            sampleRate: 48000,
            channels: 2,
            bitDepth: 16,
          ),
          device: const OutputDevice(OutputKind.wired, sampleRate: 48000),
        );
        final sendspin = p.stages.firstWhere((s) => s.title == 'Sendspin');
        expect(sendspin.detail, isEmpty);
        expect(sendspin.badge, 'PCM 16/48');
        expect(sendspin.note, 'Resampled to 48 kHz · Reduced to 16 bit');
        expect(sendspin.mark, StageMark.adjusted);
        // The phone plays the 48 kHz stream at 48 kHz.
        expect(p.stages.last.title, 'Output');
        expect(p.stages.last.mark, StageMark.intact);
      },
    );

    test('the protocol comes from the provider of the player', () {
      expect(protocolName('chromecast'), 'Chromecast');
      expect(protocolName('player_group'), isNull);
      expect(protocolName('something_new'), 'something_new');
    });
  });
}
