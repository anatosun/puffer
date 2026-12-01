import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio_media_kit/mediakit_player.dart';

/// The kind of device the sound of this device leaves through.
enum OutputKind {
  speaker,
  wired,
  usb,
  bluetooth,
  airplay,
  hdmi,
  car,

  /// The output the system picks, on a desktop where the player follows it.
  systemDefault,
  other;

  static OutputKind parse(String? name) =>
      OutputKind.values.asNameMap()[name] ?? OutputKind.other;
}

/// The device the sound of this device leaves through: its [kind], its [name] where the system gives one (`AirPods Pro`, `Scarlett 2i2 USB`), and the [sampleRate] and [bitDepth] the system opened it at, where it says.
class OutputDevice {
  const OutputDevice(this.kind, {this.name, this.sampleRate, this.bitDepth});

  /// The device as the platform channel `puffer/audio_output` describes it: `kind`, `name`, `sampleRate`, `bitDepth`.
  factory OutputDevice.fromMap(Map<String, Object?> map) => OutputDevice(
    OutputKind.parse(map['kind'] as String?),
    name: switch (map['name']) {
      final String n when n.trim().isNotEmpty => n.trim(),
      _ => null,
    },
    sampleRate: (map['sampleRate'] as num?)?.round(),
    bitDepth: (map['bitDepth'] as num?)?.round(),
  );

  /// The device mpv reports ([MediaKitPlayer.audioOutput]): the system default when it follows it, named by its description otherwise. Its sample format gives the bit depth of integer formats; a float format, which mpv mixes in, gives none.
  factory OutputDevice.fromMpv(Map<String, String> mpv) {
    final device = mpv['device'];
    final follows = device == null || device == 'auto';
    final depth = switch (mpv['format']) {
      's16' || 's16p' => 16,
      's24' || 's24p' => 24,
      's32' || 's32p' => 32,
      _ => null,
    };
    return OutputDevice(
      follows ? OutputKind.systemDefault : OutputKind.other,
      name: follows ? null : mpv['description'] ?? device,
      sampleRate: int.tryParse(mpv['samplerate'] ?? ''),
      bitDepth: depth,
    );
  }

  final OutputKind kind;
  final String? name;
  final int? sampleRate;
  final int? bitDepth;
}

const _channel = MethodChannel('puffer/audio_output');

/// Asks the system which device the sound of this device leaves through, once: Android, iOS and macOS answer through `puffer/audio_output` (`MainActivity.kt`, `AppDelegate.swift`, `MainFlutterWindow.swift`), Linux and Windows through mpv. Null when the system does not say. Nothing listens for changes, so this costs nothing until the signal path is opened.
Future<OutputDevice?> currentOutputDevice() async {
  try {
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      final map = await _channel.invokeMapMethod<String, Object?>('current');
      return map == null ? null : OutputDevice.fromMap(map);
    }
    if (Platform.isLinux || Platform.isWindows) {
      final mpv = await MediaKitPlayer.audioOutput();
      return mpv == null ? null : OutputDevice.fromMpv(mpv);
    }
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  return null;
}
