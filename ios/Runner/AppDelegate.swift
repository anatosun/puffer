import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AudioOutputPlugin") {
      AudioOutputPlugin.register(with: registrar)
    }
  }
}

/// Answers `puffer/audio_output` with the device the sound leaves through: the first output of the current route of the audio session, and the sample rate the session runs at. Asked once each time the signal path opens.
class AudioOutputPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "puffer/audio_output", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(AudioOutputPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "current" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let session = AVAudioSession.sharedInstance()
    guard let output = session.currentRoute.outputs.first else {
      result(nil)
      return
    }
    let kind: String
    switch output.portType {
    case .builtInSpeaker, .builtInReceiver: kind = "speaker"
    case .headphones, .lineOut: kind = "wired"
    case .usbAudio: kind = "usb"
    case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: kind = "bluetooth"
    case .airPlay: kind = "airplay"
    case .HDMI: kind = "hdmi"
    case .carAudio: kind = "car"
    default: kind = "other"
    }
    var info: [String: Any] = ["kind": kind, "sampleRate": session.sampleRate]
    // The speaker of the phone needs no name.
    if kind != "speaker" { info["name"] = output.portName }
    result(info)
  }
}
