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

  void _emit() => _events.add(
    PlaybackEventMessage(
      processingState: ProcessingStateMessage.ready,
      updateTime: DateTime.now(),
      updatePosition: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: const Duration(minutes: 3),
      icyMetadata: null,
      currentIndex: _index,
      androidAudioSessionId: null,
    ),
  );

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    _index = request.initialIndex ?? 0;
    _emit();
    return LoadResponse(duration: const Duration(minutes: 3));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) =>
      (_playback = Completer()).future;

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
  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      _Player(request.id);
  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async => DisposePlayerResponse();
}

/// Songs that are all downloaded.
class _Files implements PlaybackSource {
  @override
  Future<String?> localPath(String trackId) async => '/music/$trackId.flac';
  @override
  Uri streamUri(Track track) => Uri.file('/music/${track.id}.flac');
  @override
  Uri? streamUriFrom(Track track, Duration offset) => null;
  @override
  Future<void> decide(List<Track> tracks) async {}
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
    JustAudioPlatform.instance = _Platform();
    handler = PlayerHandler()..source = _Files();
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
}
