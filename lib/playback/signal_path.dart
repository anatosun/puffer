import 'dart:math';

import '../core/audio_output.dart';
import '../data/music_assistant/ma_models.dart';
import '../data/subsonic/models.dart';
import '../l10n/l10n.dart';
import '../sendspin/session.dart' show AudioFormat;
import 'audio_format.dart';
import 'replay_gain.dart';

/// What a stage does to the sound, shown as the colour of its marker.
enum StageMark {
  /// The samples pass unchanged.
  intact,

  /// The samples change without loss of compression: a gain, an equaliser, a fade, another sample rate or bit depth.
  adjusted,

  /// A lossy codec: the file itself, a transcode, or Bluetooth.
  lossy,

  /// The app cannot tell.
  unknown,
}

/// What the whole path does to the sound, from the marks of its stages.
enum PathVerdict {
  /// Every stage is known to pass the samples unchanged.
  bitPerfect,

  /// No stage is lossy or adjusts the sound, but one the app cannot see into may.
  lossless,

  /// No stage is lossy, but one changes the sound.
  adjusted,

  /// A stage is lossy.
  lossy;

  String get label => switch (this) {
    PathVerdict.bitPerfect => l10n.signalPathBitPerfect,
    PathVerdict.lossless => l10n.signalPathLossless,
    PathVerdict.adjusted => l10n.signalPathAdjusted,
    PathVerdict.lossy => l10n.signalPathLossy,
  };
}

/// One step of the sound on its way from the file on the server to the ear: its [title], what it does ([detail], with a [note] below), the format of the sound at this step as a [badge], and its [mark]. A stage that only says a format has an empty [detail].
class SignalStage {
  const SignalStage({
    required this.title,
    required this.detail,
    required this.mark,
    this.note,
    this.badge,
  });

  final String title;
  final String detail;
  final String? note;

  /// The codec and the quality, as the badges of the player show them: `FLAC 24/96`, `MP3 320 kbps`, or `96 kHz` for an output device.
  final String? badge;
  final StageMark mark;
}

/// The stages of the sound of the song that plays, in order.
class SignalPath {
  const SignalPath(this.stages);

  final List<SignalStage> stages;

  PathVerdict get verdict {
    final marks = {for (final s in stages) s.mark};
    if (marks.contains(StageMark.lossy)) return PathVerdict.lossy;
    if (marks.contains(StageMark.adjusted)) return PathVerdict.adjusted;
    if (marks.contains(StageMark.unknown)) return PathVerdict.lossless;
    return PathVerdict.bitPerfect;
  }
}

// ------------------------------------------------------------ formatting

/// `44.1 kHz`, `96 kHz`.
String kilohertz(int rate) => rate % 1000 == 0
    ? '${rate ~/ 1000} kHz'
    : '${(rate / 1000).toStringAsFixed(1)} kHz';

/// `−4.2 dB`, `+1.5 dB`, with a true minus sign.
String decibels(double db) {
  final rounded = double.parse(db.toStringAsFixed(1));
  final sign = rounded > 0 ? '+' : (rounded < 0 ? '−' : '');
  return '$sign${rounded.abs().toStringAsFixed(1)} dB';
}

String _lufs(double value) =>
    '${value < 0 ? '−' : ''}${value.abs().toStringAsFixed(1)}';

/// The codec as shown: `FLAC`, and `PCM` for Music Assistant's `pcm_s24le` and its kind.
String codecName(String codec) =>
    codec.toLowerCase().startsWith('pcm') ? 'PCM' : codec.toUpperCase();

/// Whether [codec], an extension, a Subsonic suffix or a content type of Music Assistant, compresses without loss.
bool isLosslessCodec(String codec) {
  final c = codec.toLowerCase();
  return c.startsWith('pcm') || isLosslessFormat(c);
}

/// The badge of audio in [codec], as the player shows it: `FLAC 24/96`, `MP3 320 kbps`, `PCM 16 bit`.
String badgeText(
  String codec, {
  int? sampleRate,
  int? bitDepth,
  int? bitRate,
}) => formatLabel((
  codec: codecName(codec),
  quality: qualityText(
    lossless: isLosslessCodec(codec),
    sampleRate: sampleRate,
    bitDepth: bitDepth,
    bitRate: bitRate,
  ),
));

/// What a format at [rate] and [depth] does to audio at [fromRate] and [fromDepth]: whether it changes it, and the notes that say how. A value not known compares as equal.
({bool changes, List<String> notes}) _conversion({
  int? fromRate,
  int? fromDepth,
  int? rate,
  int? depth,
}) {
  final notes = [
    if (rate != null && fromRate != null && rate > 0 && rate != fromRate)
      l10n.resampledTo(kilohertz(rate)),
    if (depth != null && fromDepth != null && depth > 0 && depth < fromDepth)
      l10n.bitDepthReducedTo(depth),
  ];
  return (changes: notes.isNotEmpty, notes: notes);
}

// ------------------------------------------------------------ stages

int? _rate(Track t) => t.json['samplingRate'] as int?;
int? _depth(Track t) => t.json['bitDepth'] as int?;

/// The file on the server.
SignalStage sourceStage(Track track) => SignalStage(
  title: l10n.source,
  detail: l10n.fileOnServer,
  badge: badgeText(
    track.suffix,
    sampleRate: _rate(track),
    bitDepth: _depth(track),
    bitRate: track.bitRate,
  ),
  mark: isLosslessCodec(track.suffix) ? StageMark.intact : StageMark.lossy,
);

/// How the file reaches this device: as it is, streamed or downloaded, or transcoded by the server. A transcode to a lossless format keeps every sample.
SignalStage deliveryStage(Track track, Delivery delivery) {
  final downloaded = delivery.source == PlayingSource.download;
  if (!isTranscoded(track, delivery)) {
    return SignalStage(
      title: l10n.stageDelivery,
      detail: downloaded ? l10n.downloadedFile : l10n.originalFileStreamed,
      mark: StageMark.intact,
    );
  }
  final format = delivery.format!;
  final lossless = isLosslessCodec(format);
  return SignalStage(
    title: l10n.stageDelivery,
    detail: l10n.transcodedByTheServer,
    badge: badgeText(format, bitRate: deliveredBitRate(track, delivery)),
    note: downloaded ? l10n.downloadedFile : null,
    mark: lossless ? StageMark.intact : StageMark.lossy,
  );
}

/// The ReplayGain this device applies, which can only lower the volume.
SignalStage replayGainStage(Track track, ReplayGainMode mode) {
  final title = l10n.stageLoudness;
  if (mode == ReplayGainMode.off) {
    return SignalStage(
      title: title,
      detail: l10n.stageOff,
      mark: StageMark.intact,
    );
  }
  if (track.json['replayGain'] == null) {
    return SignalStage(
      title: title,
      detail: l10n.replayGainNoData,
      mark: StageMark.intact,
    );
  }
  final volume = replayGainVolume(track, mode);
  final db = volume <= 0 ? -96.0 : 20 * log(volume) / ln10;
  if (db.abs() < 0.05) {
    return SignalStage(
      title: title,
      detail: l10n.replayGainNoChange(mode.label),
      mark: StageMark.intact,
    );
  }
  return SignalStage(
    title: title,
    detail: l10n.replayGainApplied(mode.label, decibels(db)),
    mark: StageMark.adjusted,
  );
}

/// The crossfade of this device, which never fades between songs of one album.
SignalStage crossfadeStage(int seconds) => seconds <= 0
    ? SignalStage(
        title: l10n.crossfade,
        detail: l10n.stageOff,
        mark: StageMark.intact,
      )
    : SignalStage(
        title: l10n.crossfade,
        detail: l10n.crossfadeBetweenAlbums(seconds),
        mark: StageMark.adjusted,
      );

String _kindLabel(OutputKind kind) => switch (kind) {
  OutputKind.speaker => l10n.outputSpeaker,
  OutputKind.wired => l10n.outputWired,
  OutputKind.usb => l10n.outputUsb,
  OutputKind.bluetooth => l10n.outputBluetooth,
  OutputKind.airplay => 'AirPlay',
  OutputKind.hdmi => 'HDMI',
  OutputKind.car => l10n.outputCar,
  OutputKind.systemDefault => l10n.outputSystemDefault,
  OutputKind.other => l10n.outputOther,
};

/// The device the sound of this device leaves through, which receives audio at [fromRate] and [fromDepth]. Bluetooth encodes it again with a lossy codec. A device whose rate the system does not give may be resampled by the system mixer, which the app cannot see.
SignalStage outputStage(OutputDevice? device, {int? fromRate, int? fromDepth}) {
  final title = l10n.stageOutput;
  if (device == null) {
    return SignalStage(
      title: title,
      detail: l10n.outputOther,
      mark: StageMark.unknown,
    );
  }
  final kind = _kindLabel(device.kind);
  final name = device.name;
  final format = qualityText(
    lossless: true,
    sampleRate: device.sampleRate,
    bitDepth: device.bitDepth,
  );
  final conversion = _conversion(
    fromRate: fromRate,
    fromDepth: fromDepth,
    rate: device.sampleRate,
    depth: device.bitDepth,
  );
  final notes = [
    if (name != null) kind,
    ...conversion.notes,
    if (device.kind == OutputKind.bluetooth) l10n.bluetoothReencodes,
    if (device.sampleRate == null && device.kind != OutputKind.bluetooth)
      l10n.systemMayResample,
  ];
  return SignalStage(
    title: title,
    detail: name ?? kind,
    note: notes.isEmpty ? null : notes.join(' · '),
    badge: format,
    mark: switch (device.kind) {
      OutputKind.bluetooth => StageMark.lossy,
      _ when conversion.changes => StageMark.adjusted,
      _ when device.sampleRate == null => StageMark.unknown,
      _ => StageMark.intact,
    },
  );
}

// ------------------------------------------------------------ paths

/// The path of a song this device plays: the file on the server, how it arrives, the ReplayGain and crossfade of this device, the [player] that decodes it (ExoPlayer, AVPlayer or mpv), and the [device] it leaves through.
SignalPath localSignalPath({
  required Track track,
  required Delivery delivery,
  required ReplayGainMode replayGain,
  required int crossfadeSeconds,
  required String player,
  OutputDevice? device,
}) {
  // A lossy transcode leaves the rate and depth of the file unknown.
  final known = !isTranscoded(track, delivery);
  return SignalPath([
    sourceStage(track),
    deliveryStage(track, delivery),
    replayGainStage(track, replayGain),
    crossfadeStage(crossfadeSeconds),
    SignalStage(
      title: l10n.stagePlayer,
      detail: player,
      mark: StageMark.intact,
    ),
    outputStage(
      device,
      fromRate: known ? _rate(track) : null,
      fromDepth: known ? _depth(track) : null,
    ),
  ]);
}

/// The name of the protocol of a Music Assistant player from the domain of its provider, or null for a group of Music Assistant, whose members each have their own.
String? protocolName(String? domain) => switch (domain) {
  null || 'universal_group' || 'player_group' || 'sync_group' => null,
  'airplay' => 'AirPlay',
  'chromecast' => 'Chromecast',
  'sendspin' => 'Sendspin',
  'sonos' || 'sonos_s1' => 'Sonos',
  'snapcast' => 'Snapcast',
  'squeezelite' || 'slimproto' => 'Squeezelite',
  'dlna' => 'DLNA',
  'bluesound' => 'BluOS',
  'musiccast' => 'MusicCast',
  'hass_players' => 'Home Assistant',
  'fully_kiosk' => 'Fully Kiosk',
  _ => domain,
};

/// The path of a song a Music Assistant player plays: the file on the server, Music Assistant reading it ([viaProvider]: through its OpenSubsonic provider rather than the stream URL), its normalisation, the DSP of the player, its crossfade, and the player. When the player is this phone as a Sendspin speaker, [sendspin] is the format the stream reaches it in, and [device] the output of the phone.
///
/// Music Assistant reports how it streams an item ([MaQueueItem.streamDetails]) once the item plays; until then the stages of Music Assistant show as unknown.
SignalPath speakerSignalPath({
  Track? track,
  MaQueueItem? item,
  MaQueue? queue,
  MaPlayer? player,
  required String playerId,
  required bool viaProvider,
  bool thisPhone = false,
  AudioFormat? sendspin,
  OutputDevice? device,
}) {
  final details = item?.streamDetails;
  final input = details?.audioFormat;
  final stages = <SignalStage>[if (track != null) sourceStage(track)];

  // Music Assistant reading the file.
  final inputCodec = input?.contentType;
  final sourceLossless = track == null || isLosslessCodec(track.suffix);
  stages.add(
    SignalStage(
      title: 'Music Assistant',
      detail: viaProvider ? l10n.maFetchesProvider : l10n.maFetchesStream,
      note: details == null ? l10n.maDetailsOnceStarted : null,
      badge: inputCodec == null
          ? null
          : badgeText(
              inputCodec,
              sampleRate: input!.sampleRate,
              bitDepth: input.bitDepth,
              bitRate: input.bitRate,
            ),
      mark: details == null || inputCodec == null
          ? StageMark.unknown
          : sourceLossless && !isLosslessCodec(inputCodec)
          ? StageMark.lossy
          : StageMark.intact,
    ),
  );

  if (details != null) {
    final normalisation = _normalisationStage(details);
    if (normalisation != null) stages.add(normalisation);
    final dsp = details.dspFor(playerId);
    if (dsp != null) stages.add(_dspStage(dsp));
  }
  if (queue?.json['crossfade_enabled'] case final bool fades) {
    stages.add(
      SignalStage(
        title: l10n.crossfade,
        detail: fades ? l10n.fadesBetweenSongs : l10n.stageOff,
        mark: fades ? StageMark.adjusted : StageMark.intact,
      ),
    );
  }

  final fromRate = input?.sampleRate ?? (track == null ? null : _rate(track));
  final fromDepth = input?.bitDepth ?? (track == null ? null : _depth(track));
  final group = player != null && player.isGroup;
  if (thisPhone) {
    final format = sendspin;
    final conversion = _conversion(
      fromRate: fromRate,
      fromDepth: fromDepth,
      rate: format?.sampleRate,
      depth: format?.bitDepth,
    );
    stages.add(
      SignalStage(
        title: 'Sendspin',
        detail: format == null ? l10n.outputOther : '',
        badge: format == null
            ? null
            : badgeText(
                format.codec,
                sampleRate: format.sampleRate,
                bitDepth: format.bitDepth,
              ),
        note: [
          ...conversion.notes,
          if (group) l10n.playsInSyncGroup,
        ].join(' · ').emptyToNull,
        mark: format == null
            ? StageMark.unknown
            : !isLosslessCodec(format.codec)
            ? StageMark.lossy
            : conversion.changes
            ? StageMark.adjusted
            : StageMark.intact,
      ),
    );
    stages.add(
      outputStage(
        device,
        fromRate: format?.sampleRate,
        fromDepth: format?.bitDepth,
      ),
    );
    return SignalPath(stages);
  }

  final output = details?.dspFor(playerId)?.outputFormat;
  final outputCodec = output?.contentType;
  final conversion = _conversion(
    fromRate: fromRate,
    fromDepth: fromDepth,
    rate: output?.sampleRate,
    depth: output?.bitDepth,
  );
  final protocol = protocolName(player?.providerDomain);
  stages.add(
    SignalStage(
      title: l10n.stageOutput,
      detail: [player?.name ?? playerId, ?protocol].join(' · '),
      badge: outputCodec == null
          ? null
          : badgeText(
              outputCodec,
              sampleRate: output!.sampleRate,
              bitDepth: output.bitDepth,
              bitRate: output.bitRate,
            ),
      note: [
        ...conversion.notes,
        if (group) l10n.playsInSyncGroup,
      ].join(' · ').emptyToNull,
      mark: outputCodec == null
          ? StageMark.unknown
          : !isLosslessCodec(outputCodec)
          ? StageMark.lossy
          : conversion.changes
          ? StageMark.adjusted
          : StageMark.intact,
    ),
  );
  return SignalPath(stages);
}

/// The loudness normalisation of Music Assistant, or null when it reports no mode.
SignalStage? _normalisationStage(MaStreamDetails details) {
  final mode = details.normalizationMode;
  if (mode == null) return null;
  final title = l10n.stageNormalisation;
  final target = details.targetLoudness;
  final loudness = details.prefersAlbumLoudness
      ? details.albumLoudness ?? details.loudness
      : details.loudness ?? details.albumLoudness;
  return switch (mode) {
    'disabled' => SignalStage(
      title: title,
      detail: l10n.stageOff,
      mark: StageMark.intact,
    ),
    'measurement_only' => SignalStage(
      title: title,
      detail: l10n.normalisationMeasuring,
      mark: StageMark.intact,
    ),
    'dynamic' || 'fallback_dynamic' when target != null => SignalStage(
      title: title,
      detail: l10n.normalisationDynamic(_lufs(target)),
      mark: StageMark.adjusted,
    ),
    _ when loudness != null && target != null => SignalStage(
      title: title,
      detail: decibels(target - loudness),
      note: l10n.loudnessMeasured(_lufs(loudness), _lufs(target)),
      mark: StageMark.adjusted,
    ),
    _ => SignalStage(title: title, detail: mode, mark: StageMark.adjusted),
  };
}

/// The equaliser and gains of a player.
SignalStage _dspStage(MaDspDetails dsp) {
  const title = 'DSP';
  if (!dsp.enabled) {
    return SignalStage(
      title: title,
      detail: dsp.state == 'disabled_by_unsupported_group'
          ? l10n.dspOffInGroup
          : l10n.stageOff,
      mark: StageMark.intact,
    );
  }
  final parts = [
    for (final f in dsp.filters)
      switch (f) {
        'parametric_eq' => l10n.dspEqualiser,
        'tone_control' => l10n.dspTone,
        _ => f,
      },
    if (dsp.inputGain.abs() >= 0.05) l10n.dspGain(decibels(dsp.inputGain)),
    if (dsp.outputGain.abs() >= 0.05) l10n.dspGain(decibels(dsp.outputGain)),
  ];
  return parts.isEmpty
      ? SignalStage(title: title, detail: l10n.stageOff, mark: StageMark.intact)
      : SignalStage(
          title: title,
          detail: parts.join(' · '),
          mark: StageMark.adjusted,
        );
}

extension on String {
  String? get emptyToNull => isEmpty ? null : this;
}
