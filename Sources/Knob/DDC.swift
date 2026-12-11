import CIOAV
import Foundation
import IOKit
import os

let ddcLog = Logger(subsystem: "com.jonstuebe.knob", category: "ddc")

/// MCCS VCP feature codes used here.
enum VCP: UInt8 {
    case brightness = 0x10
    case inputSource = 0x60
    case volume = 0x62

    /// Names accepted on the command line.
    static let names: [String: VCP] = ["brightness": .brightness, "input": .inputSource, "volume": .volume]
}

/// One display's DDC/CI channel, sent as I2C over the DisplayPort AUX channel.
///
/// Not thread-safe: use each channel from one serial queue.
final class DDCChannel {
    /// 7-bit I2C address of the display's DDC/CI endpoint (0x6E / 0x6F on the wire).
    private static let chipAddress: UInt32 = 0x37
    /// DDC/CI "host" source address, sent as the first byte of every message.
    private static let hostAddress: UInt32 = 0x51

    private let service: IOAVService
    let label: String

    init?(service entry: io_service_t, label: String) {
        guard let service = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) else { return nil }
        self.service = service
        self.label = label
    }

    /// "Set VCP Feature": 0x84 (0x80 | 4 bytes), 0x03 (opcode), code, value hi, value lo, checksum.
    @discardableResult
    func write(_ code: VCP, value: UInt16) -> Bool {
        var packet: [UInt8] = [0x84, 0x03, code.rawValue, UInt8(value >> 8), UInt8(value & 0xFF), 0]
        packet[5] = Self.checksum(seed: 0x6E ^ 0x51, packet[0..<5])

        // Send twice, like MonitorControl: some monitors miss the first write after idle.
        var ok = false
        for _ in 0..<2 {
            usleep(10_000)
            if IOAVServiceWriteI2C(service, Self.chipAddress, Self.hostAddress, packet, UInt32(packet.count)) == kIOReturnSuccess {
                ok = true
            }
        }
        if ok {
            ddcLog.notice("DDC write \(self.label, privacy: .public) VCP 0x\(String(code.rawValue, radix: 16), privacy: .public) = \(value)")
        } else {
            ddcLog.error("DDC write FAILED \(self.label, privacy: .public) VCP 0x\(String(code.rawValue, radix: 16), privacy: .public) = \(value)")
        }
        return ok
    }

    /// "Get VCP Feature": request 0x82, 0x01, code, checksum. Reply (11 bytes):
    /// [0x6E, 0x88, 0x02, result, code, type, max hi, max lo, cur hi, cur lo, checksum]
    func read(_ code: VCP) -> (current: UInt16, max: UInt16)? {
        var request: [UInt8] = [0x82, 0x01, code.rawValue, 0]
        // m1ddc and MonitorControl seed a read request's checksum with 0x6E only.
        // Monitors accept it, so the proven version is kept.
        request[3] = Self.checksum(seed: 0x6E, request[0..<3])

        for attempt in 1...4 {
            usleep(10_000)
            guard IOAVServiceWriteI2C(service, Self.chipAddress, Self.hostAddress, request, UInt32(request.count)) == kIOReturnSuccess else {
                usleep(20_000)
                continue
            }
            // The display needs at least 40 ms to prepare its reply.
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            let kr = IOAVServiceReadI2C(service, Self.chipAddress, Self.hostAddress, &reply, UInt32(reply.count))
            if kr == kIOReturnSuccess,
               Self.checksum(seed: 0x50, reply[0..<10]) == reply[10],
               reply[2] == 0x02, // VCP feature reply opcode
               reply[3] == 0x00, // result: no error
               reply[4] == code.rawValue
            {
                let max = UInt16(reply[6]) << 8 | UInt16(reply[7])
                let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
                ddcLog.notice("DDC read \(self.label, privacy: .public) VCP 0x\(String(code.rawValue, radix: 16), privacy: .public) = \(current)/\(max) (attempt \(attempt))")
                return (current, max)
            }
            usleep(20_000)
        }
        ddcLog.error("DDC read FAILED \(self.label, privacy: .public) VCP 0x\(String(code.rawValue, radix: 16), privacy: .public)")
        return nil
    }

    /// "Capabilities Request": 0x83, 0xF3, offset hi, offset lo, checksum. Each reply is
    /// [0x6E, 0x80 | length, 0xE3, offset hi, offset lo, data…, checksum], where length counts
    /// the opcode and offset bytes too. A reply with no data ends the string.
    /// Takes about a second: the string is a few hundred bytes, 32 at a time.
    func capabilities() -> String? {
        var result: [UInt8] = []
        var chunk = 0
        while result.count < 2048 && chunk < 100 {
            chunk += 1
            let offset = UInt16(result.count)
            var request: [UInt8] = [0x83, 0xF3, UInt8(offset >> 8), UInt8(offset & 0xFF), 0]
            request[4] = Self.checksum(seed: 0x6E, request[0..<4])
            var data: [UInt8]?
            for _ in 1...4 {
                usleep(10_000)
                guard IOAVServiceWriteI2C(service, Self.chipAddress, Self.hostAddress, request, UInt32(request.count)) == kIOReturnSuccess else {
                    usleep(20_000)
                    continue
                }
                usleep(50_000)
                var reply = [UInt8](repeating: 0, count: 38)
                guard IOAVServiceReadI2C(service, Self.chipAddress, Self.hostAddress, &reply, UInt32(reply.count)) == kIOReturnSuccess else { continue }
                let length = Int(reply[1] & 0x7F)
                guard reply[1] & 0x80 != 0, length >= 3, length <= 35, reply[2] == 0xE3,
                      UInt16(reply[3]) << 8 | UInt16(reply[4]) == offset,
                      Self.checksum(seed: 0x50, reply[0..<(2 + length)]) == reply[2 + length] else { continue }
                data = Array(reply[5..<(2 + length)])
                break
            }
            // Some monitors answer the request past the end with a malformed reply instead of
            // an empty one, so a failure after some data counts as the end.
            if data == nil && result.contains(UInt8(ascii: ")")) { break }
            guard let data else {
                ddcLog.error("DDC capabilities read FAILED \(self.label, privacy: .public) at offset \(offset)")
                return nil
            }
            if data.isEmpty { break }
            result += data
        }
        let text = String(decoding: result.filter { $0 != 0 }, as: UTF8.self)
        ddcLog.notice("DDC capabilities \(self.label, privacy: .public): \(text, privacy: .public)")
        return text
    }

    private static func checksum(seed: UInt8, _ bytes: ArraySlice<UInt8>) -> UInt8 {
        bytes.reduce(seed, ^)
    }
}
