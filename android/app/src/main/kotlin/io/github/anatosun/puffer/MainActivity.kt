package io.github.anatosun.puffer

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Asked once each time the signal path opens; nothing listens for changes of route.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puffer/audio_output")
            .setMethodCallHandler { call, result ->
                if (call.method == "current") result.success(currentOutput()) else result.notImplemented()
            }
    }

    /** The device media plays through: the one the system routes media to, from Android 13, and before it the likeliest of the connected outputs, Bluetooth before USB before wired before the speaker. The name is the product name of the device; the speaker's would be that of the phone, so it has none. */
    private fun currentOutput(): Map<String, Any?>? {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val routed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                audio.getAudioDevicesForAttributes(
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build(),
                ).firstOrNull()
            } catch (e: Exception) {
                null
            }
        } else {
            null
        }
        val device = routed
            ?: audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                .filter { rank(kind(it.type)) > 0 }
                .maxByOrNull { rank(kind(it.type)) }
            ?: return null
        val kind = kind(device.type)
        return mapOf(
            "kind" to kind,
            "name" to if (kind == "speaker") null else device.productName?.toString(),
        )
    }

    private fun kind(type: Int): String = when (type) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER, AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE -> "speaker"
        AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL,
        AudioDeviceInfo.TYPE_AUX_LINE -> "wired"
        AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_ACCESSORY -> "usb"
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER,
        AudioDeviceInfo.TYPE_BLE_BROADCAST -> "bluetooth"
        AudioDeviceInfo.TYPE_HDMI, AudioDeviceInfo.TYPE_HDMI_ARC,
        AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi"
        AudioDeviceInfo.TYPE_BUS -> "car"
        AudioDeviceInfo.TYPE_BUILTIN_EARPIECE, AudioDeviceInfo.TYPE_TELEPHONY,
        AudioDeviceInfo.TYPE_REMOTE_SUBMIX -> "none"
        else -> "other"
    }

    /** How likely media plays through a device of [kind] when several are connected. */
    private fun rank(kind: String): Int = when (kind) {
        "bluetooth" -> 6
        "usb" -> 5
        "wired" -> 4
        "hdmi" -> 3
        "car" -> 2
        "speaker" -> 1
        else -> 0
    }
}
