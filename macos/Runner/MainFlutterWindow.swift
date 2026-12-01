import Cocoa
import CoreAudio
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // The smallest window that still fits the phone layout; AppKit keeps the frame across starts.
    self.contentMinSize = NSSize(width: 400, height: 560)
    self.setFrameAutosaveName("PufferMainWindow")

    RegisterGeneratedPlugins(registry: flutterViewController)
    AudioOutputPlugin.register(
      with: flutterViewController.registrar(forPlugin: "AudioOutputPlugin"))

    super.awakeFromNib()
  }
}

/// Answers `puffer/audio_output` with the default output device of the system, which AVPlayer plays through: its name, the sample rate it runs at and how it is connected. Asked once each time the signal path opens.
class AudioOutputPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "puffer/audio_output", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(AudioOutputPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "current" else {
      result(FlutterMethodNotImplemented)
      return
    }
    result(AudioOutputPlugin.defaultOutput())
  }

  private static func defaultOutput() -> [String: Any]? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
    else { return nil }

    var info: [String: Any] = ["kind": "other"]
    var name: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    address.mSelector = kAudioObjectPropertyName
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
      let name = name
    {
      info["name"] = name.takeRetainedValue() as String
    }
    var rate = Float64(0)
    size = UInt32(MemoryLayout<Float64>.size)
    address.mSelector = kAudioDevicePropertyNominalSampleRate
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr {
      info["sampleRate"] = rate
    }
    var transport = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    address.mSelector = kAudioDevicePropertyTransportType
    if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr {
      switch transport {
      case kAudioDeviceTransportTypeBuiltIn: info["kind"] = "speaker"
      case kAudioDeviceTransportTypeUSB: info["kind"] = "usb"
      case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
        info["kind"] = "bluetooth"
      case kAudioDeviceTransportTypeAirPlay: info["kind"] = "airplay"
      case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
        info["kind"] = "hdmi"
      default: break
      }
    }
    return info
  }
}
