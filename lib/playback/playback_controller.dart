import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../data/subsonic/models.dart';
import 'player_handler.dart';

enum Repeat { off, one, all }

class QueueEntry {
  const QueueEntry({
    required this.id,
    this.trackId,
    required this.title,
    this.artist,
    this.coverArt,
    this.imageUrl,
  });

  /// The ID of the entry in the queue of the output.
  final String id;

  /// The Subsonic song, when the entry is one. On the phone it is [id]; on Music Assistant the queue has IDs of its own.
  final String? trackId;
  final String title;
  final String? artist;
  final String? coverArt;

  /// Artwork from Music Assistant, used when [coverArt] is unknown.
  final Uri? imageUrl;
}

/// What is playing, on the phone or on a Music Assistant player. The now-playing screen reads only this.
class NowPlaying {
  const NowPlaying({
    this.track,
    required this.title,
    this.artist,
    this.album,
    this.coverArt,
    this.imageUrl,
    this.duration = Duration.zero,
    this.position = Duration.zero,
    this.buffered,
    required this.positionAt,
    this.playing = false,
    this.buffering = false,
    this.shuffle = false,
    this.repeat = Repeat.off,
    this.queue = const [],
    this.index,
    this.outputName,
    this.volume,
    this.autoplay,
  });

  /// The Subsonic track, when known.
  final Track? track;
  final String title;
  final String? artist;
  final String? album;
  final String? coverArt;

  /// Artwork from Music Assistant, used when [coverArt] is unknown.
  final Uri? imageUrl;
  final Duration duration;
  final Duration position;

  /// How much of the song is on this device: all of it for a downloaded or cached song, else how far the player or the cache has loaded it. Null when the output does not report it, as Music Assistant does not.
  final Duration? buffered;
  final DateTime positionAt;
  final bool playing;
  final bool buffering;
  final bool shuffle;
  final Repeat repeat;
  final List<QueueEntry> queue;
  final int? index;

  /// The Music Assistant player, or null for this device.
  final String? outputName;

  /// Volume from 0 to 100 of the Music Assistant player.
  final int? volume;

  /// Whether the Music Assistant queue fills itself with similar songs (its Autoplay); null on this device, whose endless radio is a setting of the app.
  final bool? autoplay;

  /// The same song shown as loading, paused where it stands, as while the queue moves to another output.
  NowPlaying loading() {
    final now = DateTime.now();
    return NowPlaying(
      track: track,
      title: title,
      artist: artist,
      album: album,
      coverArt: coverArt,
      imageUrl: imageUrl,
      duration: duration,
      position: positionNow(now),
      buffered: buffered,
      positionAt: now,
      buffering: true,
      shuffle: shuffle,
      repeat: repeat,
      queue: queue,
      index: index,
      outputName: outputName,
      volume: volume,
      autoplay: autoplay,
    );
  }

  Duration positionNow([DateTime? now]) {
    if (!playing) return position;
    final value = position + (now ?? DateTime.now()).difference(positionAt);
    return duration > Duration.zero && value > duration ? duration : value;
  }
}

/// Whether a song of [duration] counts as played after [played]: half of it, or four minutes. Plays are reported to the server from this point.
bool countsAsPlayed(Duration played, Duration duration) =>
    duration > Duration.zero &&
    (played >= duration * 0.5 || played >= const Duration(minutes: 4));

class QueueSnapshot {
  const QueueSnapshot(
    this.tracks,
    this.index,
    this.position, {
    required this.playing,
  });

  final List<Track> tracks;
  final int index;
  final Duration position;
  final bool playing;
}

abstract class PlaybackController {
  Stream<NowPlaying?> get state;
  NowPlaying? get current;

  Future<void> playTracks(
    List<Track> tracks, {
    int index = 0,
    bool shuffle = false,
  });

  /// Plays [tracks] from [position] of the song at [index], as a queue that moves here or an earlier queue played again. With [play] off it ends paused there.
  Future<void> playFrom(
    List<Track> tracks,
    int index,
    Duration position, {
    required bool play,
  });
  Future<void> playNext(List<Track> tracks);
  Future<void> addTracks(List<Track> tracks);

  /// Makes [tracks] the queue while the song playing, `tracks[index]`, plays on, as "Play album" does. The song is not interrupted where the output allows it; there, the songs already played before it may stay in the queue.
  Future<void> continueWith(List<Track> tracks, int index);

  /// Replaces the songs after the one that plays with [tracks], as a radio does. The song that plays and those before it stay, so the song plays on. With nothing loaded, [tracks] play.
  Future<void> replaceUpcoming(List<Track> tracks);
  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> seek(Duration position);
  Future<void> skipTo(int index);
  Future<void> setShuffle(bool enabled);
  Future<void> setRepeat(Repeat repeat);
  Future<void> removeAt(int index);
  Future<void> move(int from, int to);
  Future<void> setVolume(int volume);

  /// Stops playback and clears what is playing.
  Future<void> stop();

  /// The queue as Subsonic tracks with the current index and position, so it can move to another output. Null when the queue cannot be mapped to tracks.
  Future<QueueSnapshot?> snapshot();
  void dispose();
}

/// Plays on this device through [PlayerHandler].
class LocalPlaybackController implements PlaybackController {
  LocalPlaybackController(this.handler) {
    _subscriptions = [
      handler.mediaItem.listen((_) => _emit()),
      handler.playbackState.listen((_) => _emit()),
      handler.queue.listen((_) => _emit()),
      handler.bufferedChanges.listen((_) => _emit()),
    ];
  }

  final PlayerHandler handler;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _controller = StreamController<NowPlaying?>.broadcast();
  NowPlaying? _current;

  /// The entries of the queue the handler last listed, kept until it lists another, since the state changes far more often than the queue.
  List<QueueEntry> _queue = const [];
  List<MediaItem>? _queueSource;

  @override
  NowPlaying? get current => _current ?? _build();

  @override
  Stream<NowPlaying?> get state async* {
    yield current;
    yield* _controller.stream;
  }

  void _emit() {
    _current = _build();
    _controller.add(_current);
  }

  NowPlaying? _build() {
    final item = handler.mediaItem.value;
    if (item == null) return null;
    final s = handler.playbackState.value;
    final track = handler.currentTrack;
    return NowPlaying(
      track: track,
      title: item.title,
      artist: item.artist,
      album: item.album,
      coverArt: track?.coverArt,
      duration: item.duration ?? Duration.zero,
      position: s.updatePosition,
      buffered: handler.buffered,
      positionAt: s.updateTime,
      playing: s.playing,
      buffering:
          s.processingState == AudioProcessingState.loading ||
          s.processingState == AudioProcessingState.buffering,
      shuffle: s.shuffleMode != AudioServiceShuffleMode.none,
      repeat: switch (s.repeatMode) {
        AudioServiceRepeatMode.none => Repeat.off,
        AudioServiceRepeatMode.one => Repeat.one,
        _ => Repeat.all,
      },
      queue: _entries(),
      index: s.queueIndex,
    );
  }

  List<QueueEntry> _entries() {
    final items = handler.queue.value;
    if (identical(items, _queueSource)) return _queue;
    final covers = {for (final t in handler.tracks) t.id: t.coverArt};
    _queueSource = items;
    return _queue = [
      for (final m in items)
        QueueEntry(
          id: m.id,
          trackId: m.id,
          title: m.title,
          artist: m.artist,
          coverArt: covers[m.id],
        ),
    ];
  }

  @override
  Future<void> playTracks(
    List<Track> tracks, {
    int index = 0,
    bool shuffle = false,
  }) => handler.playTracks(tracks, index: index, shuffle: shuffle);

  /// The queue loads at the song and position, paused or playing as it was, so nothing sounds from its start.
  @override
  Future<void> playFrom(
    List<Track> tracks,
    int index,
    Duration position, {
    required bool play,
  }) =>
      handler.playTracks(tracks, index: index, position: position, play: play);

  /// The queue is rebuilt around the song, which then carries on from where it was.
  @override
  Future<void> continueWith(List<Track> tracks, int index) => playFrom(
    tracks,
    index,
    handler.position > const Duration(seconds: 1)
        ? handler.position
        : Duration.zero,
    play: handler.player.playing,
  );

  @override
  Future<void> replaceUpcoming(List<Track> tracks) =>
      handler.replaceUpcoming(tracks);

  @override
  Future<void> playNext(List<Track> tracks) => handler.playNext(tracks);
  @override
  Future<void> addTracks(List<Track> tracks) => handler.addTracks(tracks);
  @override
  Future<void> play() => handler.play();
  @override
  Future<void> pause() => handler.pause();
  @override
  Future<void> next() => handler.skipToNext();
  @override
  Future<void> previous() => handler.skipToPrevious();
  @override
  Future<void> seek(Duration position) => handler.seek(position);
  @override
  Future<void> skipTo(int index) => handler.skipToQueueItem(index);
  @override
  Future<void> setShuffle(bool enabled) => handler.setShuffleMode(
    enabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
  );
  @override
  Future<void> setRepeat(Repeat repeat) =>
      handler.setRepeatMode(switch (repeat) {
        Repeat.off => AudioServiceRepeatMode.none,
        Repeat.one => AudioServiceRepeatMode.one,
        Repeat.all => AudioServiceRepeatMode.all,
      });
  @override
  Future<void> removeAt(int index) => handler.removeQueueItemAt(index);
  @override
  Future<void> move(int from, int to) => handler.moveQueueItem(from, to);
  @override
  Future<void> setVolume(int volume) async {}

  @override
  Future<void> stop() => handler.stop();

  @override
  Future<QueueSnapshot?> snapshot() async {
    if (handler.tracks.isEmpty) return null;
    return QueueSnapshot(
      List.of(handler.tracks),
      handler.player.currentIndex ?? 0,
      handler.position,
      playing: handler.player.playing,
    );
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _controller.close();
  }
}
