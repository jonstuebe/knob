import Foundation
import IOKit

/// An external display with a DDC channel. Volume and brightness state is touched only on the main thread.
final class ExternalDisplay {
    /// Stable identity: the EDID UUID (also the prefix of the display's CoreAudio device UID).
    let key: String
    let name: String
    let serial: String?
    let edidUUID: String?
    /// IORegistry port node, e.g. "dispext0".
    let port: String
    let channel: DDCChannel

    var volume: Int?
    var maxVolume = 100
    /// Volume to restore on unmute. Not nil means muted (volume set to 0).
    var savedVolume: Int?
    var isMuted: Bool { savedVolume != nil }

    var brightness: Int?
    var maxBrightness = 100

    var title: String { serial.map { "\(name) · \($0)" } ?? name }

    init(key: String, name: String, serial: String?, edidUUID: String?, port: String, channel: DDCChannel) {
        self.key = key
        self.name = name
        self.serial = serial
        self.edidUUID = edidUUID
        self.port = port
        self.channel = channel
    }
}

/// Finds external displays through the IORegistry. Sends nothing to the displays.
///
/// Layout on Apple Silicon (from `ioreg -l`), walking the service plane in order:
///   dispextN
///     IOMobileFramebufferShim   ← "DisplayAttributes" (name, serial), "EDID UUID"
///       … dcpav-service-epic
///           DCPAVServiceProxy   ← "Location" = "External"; I2C goes through this
/// Each external DCPAVServiceProxy is paired with the framebuffer just before it,
/// as MonitorControl does. (Its first parent is the dcpextN coprocessor, not dispextN,
/// so walking up the tree doesn't work.)
enum DisplayFinder {
    private struct Framebuffer {
        let product: [String: Any]?
        let edidUUID: String?
        let port: String
    }

    static func find() -> [ExternalDisplay] {
        var iterator = io_iterator_t()
        guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                       IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var result: [ExternalDisplay] = []
        var lastFramebuffer: Framebuffer?
        var lastPort = ""

        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            let name = registryName(entry)

            if name.hasPrefix("dispext") || name.hasPrefix("disp0") {
                lastPort = name.components(separatedBy: "@").first ?? name
            } else if name == "IOMobileFramebufferShim" || name == "AppleCLCD2" {
                let attributes = property(entry, "DisplayAttributes") as? [String: Any]
                lastFramebuffer = Framebuffer(
                    product: attributes?["ProductAttributes"] as? [String: Any],
                    edidUUID: (property(entry, "EDID UUID") as? String)?.uppercased(),
                    port: lastPort
                )
            } else if name == "DCPAVServiceProxy" {
                defer { lastFramebuffer = nil }
                // No ProductAttributes means nothing is connected to this port.
                guard property(entry, "Location") as? String == "External",
                      let framebuffer = lastFramebuffer, let product = framebuffer.product else { continue }

                let productName = product["ProductName"] as? String ?? "External Display"
                let serial = (product["AlphanumericSerialNumber"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                guard let channel = DDCChannel(service: entry, label: serial ?? "\(productName) \(framebuffer.port)") else {
                    continue
                }
                result.append(ExternalDisplay(
                    key: framebuffer.edidUUID ?? serial ?? framebuffer.port,
                    name: productName,
                    serial: serial,
                    edidUUID: framebuffer.edidUUID,
                    port: framebuffer.port,
                    channel: channel
                ))
            }
        }
        return result.sorted { $0.port.localizedStandardCompare($1.port) == .orderedAscending }
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func registryName(_ entry: io_registry_entry_t) -> String {
        var buffer = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(entry, &buffer)
        return String(cString: buffer)
    }
}
