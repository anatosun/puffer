import '../data/subsonic/models.dart';

const _lossless = {
  'flac',
  'alac',
  'wav',
  'aiff',
  'aif',
  'ape',
  'wv',
  'dsf',
  'dff',
};

/// Whether the format with the extension [format] compresses without loss.
bool isLosslessFormat(String format) =>
    _lossless.contains(format.toLowerCase());

/// Where the audio of a song comes from on this device.
enum PlayingSource { stream, download, musicAssistant }

/// What this device gets of a song from [source]. [format] is the extension of the transcoded stream or of the downloaded file, null for the file as it is on the server. [maxBitRate] is the bit rate asked of the server in kbit/s, and [size] the bytes of the downloaded file.
typedef Delivery = ({
  PlayingSource source,
  String? format,
  int? maxBitRate,
  int? size,
});

/// Whether [delivery] is in another format than the file of [track] on the server.
bool isTranscoded(Track track, Delivery delivery) =>
    delivery.format != null &&
    delivery.format!.toLowerCase() != track.suffix.toLowerCase();

/// The bit rate of a transcoded [delivery] in kbit/s: the one asked of the server, or else the average over the downloaded file. Null when neither is known.
int? deliveredBitRate(Track track, Delivery delivery) {
  if (delivery.maxBitRate case final rate?) return rate;
  final size = delivery.size;
  final ms = track.duration.inMilliseconds;
  if (size == null || size <= 0 || ms <= 0) return null;
  // Bytes times 8 over milliseconds is kbit/s.
  return (size * 8 / ms).round();
}

/// The format of what plays, as the player shows it in two badges: the [codec], and the [quality] when known.
typedef PlayingFormat = ({String codec, String? quality});

/// The quality of audio as its badge shows it: `24/96`, or `44.1 kHz` without the depth, for lossless audio at a known rate; else the bit rate, `320 kbps`; else the depth of lossless audio, `16 bit`. Null when none is known.
String? qualityText({
  required bool lossless,
  int? sampleRate,
  int? bitDepth,
  int? bitRate,
}) {
  if (lossless && sampleRate != null && sampleRate > 0) {
    final khz = sampleRate % 1000 == 0
        ? '${sampleRate ~/ 1000}'
        : (sampleRate / 1000).toStringAsFixed(1);
    return bitDepth != null && bitDepth > 0 ? '$bitDepth/$khz' : '$khz kHz';
  }
  if (bitRate != null && bitRate > 0) return '$bitRate kbps';
  if (lossless && bitDepth != null && bitDepth > 0) return '$bitDepth bit';
  return null;
}

/// The transcoded [format] at [maxBitRate] kbit/s when it differs from the file on the server; otherwise the file itself, with bit depth and sample rate for lossless files (`24/96`, or `44.1 kHz` without the depth) and the bit rate for lossy ones.
PlayingFormat describeFormat(Track track, {String? format, int? maxBitRate}) {
  final suffix = track.suffix.toLowerCase();
  if (format != null && format.toLowerCase() != suffix) {
    return (
      codec: format.toUpperCase(),
      quality: maxBitRate == null ? null : '$maxBitRate kbps',
    );
  }
  return (
    codec: suffix.toUpperCase(),
    quality: qualityText(
      lossless: _lossless.contains(suffix),
      sampleRate: track.json['samplingRate'] as int?,
      bitDepth: track.json['bitDepth'] as int?,
      bitRate: track.bitRate,
    ),
  );
}

/// The format of [track] as [delivery] brings it to this device, as the player and the song info show it.
PlayingFormat describeDelivery(Track track, Delivery delivery) =>
    describeFormat(
      track,
      format: delivery.format,
      maxBitRate: deliveredBitRate(track, delivery),
    );

/// The format of [track] as its row shows it: the downloaded file at [downloadPath], of [downloadSize] bytes, which may be transcoded, or else the file on the server. A transcoded download has the average bit rate over its size.
PlayingFormat describeStoredFormat(
  Track track, {
  String? downloadPath,
  int? downloadSize,
}) {
  if (downloadPath == null) return describeFormat(track);
  final dot = downloadPath.lastIndexOf('.');
  final Delivery delivery = (
    source: PlayingSource.download,
    format: dot < 0 ? null : downloadPath.substring(dot + 1),
    maxBitRate: null,
    size: downloadSize,
  );
  return describeDelivery(track, delivery);
}

/// The codec and the quality of [format] in one label, such as `FLAC 24/96` or `MP3 320 kbps`, or the codec alone when the quality is unknown. A [compact] label, for the rows of a list, leaves out the units: `FLAC 44.1`, `MP3 320k`.
String formatLabel(PlayingFormat format, {bool compact = false}) {
  var quality = format.quality;
  if (compact && quality != null) {
    quality = quality.replaceAll(' kbps', 'k').replaceAll(' kHz', '');
  }
  return [format.codec, ?quality].where((part) => part.isNotEmpty).join(' ');
}
