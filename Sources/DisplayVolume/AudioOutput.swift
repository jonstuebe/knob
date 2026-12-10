import CoreAudio
import Foundation

/// The current default audio output device.
struct AudioOutput {
    let id: AudioObjectID
    let name: String
    let uid: String
    let transport: UInt32
    /// True if macOS can set this device's volume itself (then the keys are left to macOS).
    let hasVolumeControl: Bool

    /// Audio that goes over the display link. macOS can't set its volume, so DDC is needed.
    var isDisplayAudio: Bool {
        [kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeThunderbolt]
            .contains(transport)
    }

    /// Display audio UIDs look like "<EDID UUID>_<n>", e.g. 10AC1234-0000-0000-2A1F-0104B53C2278_00000010.
    var edidUUID: String {
        String(uid.split(separator: "_").first ?? "").uppercased()
    }

    static func current() -> AudioOutput? {
        var id = AudioObjectID(0)
        guard get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &id), id != 0 else {
            return nil
        }
        var transport: UInt32 = 0
        _ = get(id, kAudioDevicePropertyTransportType, &transport)
        return AudioOutput(
            id: id,
            name: string(id, kAudioObjectPropertyName) ?? "",
            uid: string(id, kAudioDevicePropertyDeviceUID) ?? "",
            transport: transport,
            hasVolumeControl: settableVolume(id)
        )
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func get(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: inout UInt32) -> Bool {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &ref) == noErr else { return nil }
        return ref?.takeRetainedValue() as String?
    }

    private static func settableVolume(_ id: AudioObjectID) -> Bool {
        for element in [kAudioObjectPropertyElementMain, 1] {
            var addr = address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
            var settable: DarwinBoolean = false
            if AudioObjectHasProperty(id, &addr),
               AudioObjectIsPropertySettable(id, &addr, &settable) == noErr,
               settable.boolValue {
                return true
            }
        }
        return false
    }
}
