import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:puffer/data/subsonic/models.dart';
import 'package:puffer/playback/player_handler.dart';

/// A native player whose `play` ends only when playback pauses, as on every platform.
class _Player extends AudioPlayerPlatform {
  _Player(super.id);

  final _events = StreamController<PlaybackEventMessage>.broadcast();
  Completer<PlayResponse>? _playback;
  int? _index;
  Duration _position = Duration.zero;
  int? _errorCode;

  /// The play requests received.
  int plays = 0;

  /// Reports that the song failed, as a stream does when the connection drops.
  void fail() {
    _errorCode = 1;
    _emit();
  }

  void _emit() => _events.add(
    PlaybackEventMessage(
      processingState: ProcessingStateMessage.ready,
      updateTime: DateTime.now(),
      updatePosition: _position,
      bufferedPosition: Duration.zero,
      duration: const Duration(minutes: 3),
      icyMetadata: null,
      currentIndex: _index,
      androidAudioSessionId: null,
      errorCode: _errorCode,
      errorMessage: _errorCode == null ? null : 'Source error',
    ),
  );

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    _index = request.initialIndex ?? 0;
    _position = request.initialPosition ?? Duration.zero;
    _emit();
    return LoadResponse(duration: const Duration(minutes: 3));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) {
    plays++;
    return (_playback = Completer()).future;
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    _playback?.complete(PlayResponse());
    _playback = null;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    _index = request.index ?? _index;
    _emit();
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async =>
      SetVolumeResponse();
  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async =>
      SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async =>
      SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest request,
  ) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();
  @override
  Future<DisposeResponse> dispose(DisposeRequest request) async {
    await _events.close();
    return DisposeResponse();
  }
}

class _Platform extends JustAudioPlatform {
  /// The native player made last.
  late _Player player;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      player = _Player(request.id);
  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async => DisposePlayerResponse();
}

/// Songs that are all downloaded.
class _Files implements PlaybackSource {
  /// Holds the next answer of the server on how songs stream, while it is set.
  Completer<void>? deciding;

  @override
  Future<String?> localPath(String trackId) async => '/music/$trackId.flac';
  @override
  Uri streamUri(Track track) => Uri.file('/music/${track.id}.flac');
  @override
  Uri? streamUriFrom(Track track, Duration offset) => null;
  @override
  Future<void> decide(List<Track> tracks) async {
    final held = deciding;
    deciding = null;
    await held?.future;
  }

  @override
  Future<String?> cachedPath(Track track) async => null;
  @override
  Future<void> prefetch(
    List<Track> upcoming, {
    required Set<Track> keep,
    required void Function(Track track, String path) ready,
    required void Function(Set<String> fileNames) removed,
    void Function(Track track, double fraction)? progress,
  }) async {}
  @override
  Uri? artUri(String? coverArt) => null;
  @override
  Future<Uri?> fetchArt(String? coverArt) async => null;
  @override
  Future<void> played(Track track, DateTime at) async {}
  @override
  double volumeFor(Track track) => 1;
  @override
  Duration get crossfade => Duration.zero;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PlayerHandler handler;
  late _Platform platform;
  late _Files files;
  final tracks = [
    for (var i = 0; i < 200; i++)
      Track({'id': 't$i', 'title': 'Song $i', 'duration': 180}),
  ];

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (_) async => null,
        );
    JustAudioPlatform.instance = platform = _Platform();
    handler = PlayerHandler()..source = files = _Files();
    addTearDown(handler.player.dispose);
  });

  // Switching outputs, replaying a past queue and "Play album" from the song that plays all wait for the queue to load, then seek or clear their loading state. They waited for the whole queue to play out, and the now-playing view stayed on the previous song, loading.
  test('playing a queue returns once it plays, not once it ends', () async {
    await handler
        .playTracks(tracks, index: 3)
        .timeout(const Duration(seconds: 2));
    expect(handler.player.playing, isTrue);
    expect(handler.mediaItem.value?.id, 't3');
  });

  test('reloading the sources returns while the song plays on', () async {
    await handler.playTracks(tracks).timeout(const Duration(seconds: 2));
    await handler.reloadSources().timeout(const Duration(seconds: 2));
    expect(handler.player.playing, isTrue);
  });

  // A paused queue that moves here from a speaker, and "Play album" while paused, sounded the start of the song before the seek and the pause that followed.
  test('a queue loads paused at a position without playing', () async {
    await handler.playTracks(
      tracks,
      index: 4,
      position: const Duration(seconds: 95),
      play: false,
    );
    await Future<void>.delayed(Duration.zero);
    expect(handler.player.playing, isFalse);
    expect(platform.player.plays, 0);
    expect(handler.player.currentIndex, 4);
    expect(handler.position, const Duration(seconds: 95));
  });

  test('play returns once playback starts', () async {
    await handler.playTracks(tracks, play: false);
    await handler.play().timeout(const Duration(seconds: 2));
    expect(handler.player.playing, isTrue);
  });

  // A car can start a queue while the queue saved at the last session is still being restored; the restore then loaded the car's songs at the saved song and position.
  test('a queue started during a restore is not overwritten', () async {
    final held = files.deciding = Completer();
    final restoring = handler.restore(tracks, 7, const Duration(minutes: 1));
    final album = tracks.sublist(50, 60);
    await handler.playTracks(album, index: 2);
    held.complete();
    await restoring;
    await Future<void>.delayed(Duration.zero);
    expect(
      [for (final t in handler.tracks) t.id],
      [for (final t in album) t.id],
    );
    expect(handler.player.currentIndex, 2);
    expect(handler.position, lessThan(const Duration(seconds: 1)));
  });

  test('a failure the player cannot get over is reported', () async {
    final errors = <Exception>[];
    handler.onError = errors.add;
    await handler.playTracks(tracks);
    // A downloaded song that fails has no other file to play from.
    platform.player.fail();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(errors, hasLength(1));
  });
}
