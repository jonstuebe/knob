import Foundation

/// MCCS input source codes (VCP 0x60).
enum InputSource {
    /// Used when the capabilities string can't be read or lists no inputs.
    static let fallback: [UInt8] = [0x0F, 0x10, 0x11, 0x12, 0x1B]

    static func name(_ code: UInt8) -> String {
        switch code {
        case 0x01: "VGA 1"
        case 0x02: "VGA 2"
        case 0x03: "DVI 1"
        case 0x04: "DVI 2"
        case 0x0F: "DisplayPort 1"
        case 0x10: "DisplayPort 2"
        case 0x11: "HDMI 1"
        case 0x12: "HDMI 2"
        case 0x13: "HDMI 3"
        case 0x14: "HDMI 4"
        // 0x1A isn't in MCCS, but ASUS monitors use it for USB-C; 0x1B is the common code.
        case 0x1A, 0x1B: "USB-C"
        default: String(format: "Input 0x%02X", code)
        }
    }

    /// Finds the list after "60(" in a capabilities string, e.g. "… 52 60(0F 11 12 1A) 62 …".
    static func parse(_ capabilities: String) -> [UInt8] {
        guard let vcp = capabilities.range(of: "vcp(") else { return [] }
        let tail = capabilities[vcp.upperBound...]
        guard let match = tail.range(of: #"(^|[\s(])60\(([0-9A-Fa-f ]+)\)"#, options: .regularExpression) else { return [] }
        let found = tail[match]
        guard let open = found.range(of: "60(") else { return [] }
        let inner = found[open.upperBound...].dropLast()
        return inner.split(separator: " ").compactMap { UInt8($0, radix: 16) }
    }
}
