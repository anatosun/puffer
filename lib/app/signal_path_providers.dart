import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/audio_output.dart';
import '../data/music_assistant/ma_models.dart';
import '../playback/signal_path.dart';
import 'playback_providers.dart';
import 'providers.dart';
import 'sendspin_providers.dart';

/// The device the sound of this device leaves through, asked of the system once each time the signal path opens ([currentOutputDevice]).
final outputDeviceProvider = FutureProvider.autoDispose<OutputDevice?>(
  (ref) => currentOutputDevice(),
);

/// The player that decodes the sound on this device: just_audio's ExoPlayer on Android and AVPlayer on Apple systems, mpv through media_kit elsewhere.
String get localPlayerName => Platform.isAndroid
    ? 'ExoPlayer'
    : Platform.isIOS || Platform.isMacOS
    ? 'AVPlayer'
    : 'mpv';

/// The signal path of the song that plays on the selected output: on this device ([localSignalPath]), or on a Music Assistant player, this phone as a Sendspin speaker included ([speakerSignalPath]). It lives while the signal path shows. Music Assistant reports the time of a playing queue each second; only a change of the current item or of the crossfade rebuilds the path.
final signalPathProvider = Provider.autoDispose<SignalPath?>((ref) {
  final track = ref.watch(nowPlayingProvider.select((s) => s.value?.track));
  final output = ref.watch(outputProvider);
  final device = ref.watch(outputDeviceProvider).value;
  if (output == null) {
    if (track == null) return null;
    return localSignalPath(
      track: track,
      delivery: ref.watch(deliveryProvider(track.id)),
      replayGain: ref.watch(replayGainProvider),
      crossfadeSeconds: ref.watch(crossfadeProvider),
      player: localPlayerName,
      device: device,
    );
  }
  // The map of the current item stays the same object while only the time changes.
  final queue = ref.watch(
    maQueuesProvider.select((q) {
      final json = q.value?[output]?.json;
      return (json?['current_item'], json?['crossfade_enabled']);
    }),
  );
  final current = ref.read(maQueuesProvider).value?[output];
  final player = ref.watch(
    maAllPlayersProvider.select(
      (players) => players.value?.where((p) => p.id == output).firstOrNull,
    ),
  );
  final thisPhone = ref.watch(
    ownPlayerIdsProvider.select((ids) => ids.contains(output)),
  );
  return speakerSignalPath(
    track: track,
    item: switch (queue.$1) {
      final MaJson item => MaQueueItem(item),
      _ => null,
    },
    queue: current,
    player: player,
    playerId: output,
    viaProvider: ref.watch(maSubsonicInstanceProvider) != null,
    thisPhone: thisPhone,
    sendspin: thisPhone
        ? ref.watch(sendspinStatusProvider.select((s) => s.value?.format))
        : null,
    device: thisPhone ? device : null,
  );
});
