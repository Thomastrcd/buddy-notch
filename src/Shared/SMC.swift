import Foundation
import IOKit

/// Minimal client for the Mac's System Management Controller (fans, temperatures).
/// Reading works for any user; writing (fan control) needs root, so only the fan helper writes.
/// Shared by the app and the helper (compiled into both).
final class SMC {
    private var conn: io_connect_t = 0

    // Mirrors the kernel's SMCParamStruct (80 bytes).
    private struct Vers { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    private struct PLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    private struct KeyInfo { var dataSize: UInt32 = 0; var dataType: UInt32 = 0; var dataAttributes: UInt8 = 0 }
    private typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                               UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    private struct Param {
        var key: UInt32 = 0
        var vers = Vers()
        var pLimit = PLimit()
        var keyInfo = KeyInfo()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }
    private enum Cmd: UInt8 { case readBytes = 5, writeBytes = 6, readKeyInfo = 9 }

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS else { return nil }
    }
    deinit { IOServiceClose(conn) }

    static func fourCC(_ s: String) -> UInt32 { s.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) } }
    static func string(_ v: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((v >> $0) & 0xff) }, encoding: .ascii) ?? ""
    }

    private func call(_ input: inout Param) -> Param? {
        var output = Param()
        var size = MemoryLayout<Param>.stride
        let r = IOConnectCallStructMethod(conn, 2, &input, MemoryLayout<Param>.stride, &output, &size)
        return r == KERN_SUCCESS && output.result == 0 ? output : nil
    }

    private func info(_ key: String) -> KeyInfo? {
        var p = Param(); p.key = Self.fourCC(key); p.data8 = Cmd.readKeyInfo.rawValue
        return call(&p)?.keyInfo
    }

    /// Raw bytes and type ("flt ", "ui8 ", "sp78"…) of a key.
    func raw(_ key: String) -> (type: String, bytes: [UInt8])? {
        guard let i = info(key), i.dataSize > 0 else { return nil }
        var p = Param(); p.key = Self.fourCC(key); p.keyInfo.dataSize = i.dataSize; p.data8 = Cmd.readBytes.rawValue
        guard let out = call(&p) else { return nil }
        let all = withUnsafeBytes(of: out.bytes) { Array($0) }
        return (Self.string(i.dataType), Array(all.prefix(Int(i.dataSize))))
    }

    /// Numeric value of a key, whatever its encoding.
    func value(_ key: String) -> Double? {
        guard let (type, b) = raw(key) else { return nil }
        switch type {
        case "flt ": guard b.count >= 4 else { return nil }
            return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
        case "ui8 ": return b.first.map(Double.init)
        case "ui16": guard b.count >= 2 else { return nil }; return Double(UInt16(b[0]) << 8 | UInt16(b[1]))
        case "ui32": guard b.count >= 4 else { return nil }; return Double(UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]))
        case "sp78": guard b.count >= 2 else { return nil }; return Double(Int16(bitPattern: UInt16(b[0]) << 8 | UInt16(b[1]))) / 256
        case "fpe2": guard b.count >= 2 else { return nil }; return Double(UInt16(b[0]) << 8 | UInt16(b[1])) / 4
        default: return nil
        }
    }

    /// Writes a value in the key's own encoding. Needs root.
    @discardableResult
    func write(_ key: String, _ v: Double) -> Bool {
        guard let i = info(key) else { return false }
        let type = Self.string(i.dataType)
        var bytes: [UInt8]
        switch type {
        case "flt ": let u = Float(v).bitPattern; bytes = [UInt8(u & 0xff), UInt8(u >> 8 & 0xff), UInt8(u >> 16 & 0xff), UInt8(u >> 24)]
        case "ui8 ": bytes = [UInt8(max(0, min(255, v)))]
        case "fpe2": let u = UInt16(max(0, v) * 4); bytes = [UInt8(u >> 8), UInt8(u & 0xff)]
        case "ui16": let u = UInt16(max(0, v)); bytes = [UInt8(u >> 8), UInt8(u & 0xff)]
        default: return false
        }
        var p = Param(); p.key = Self.fourCC(key); p.keyInfo.dataSize = i.dataSize; p.data8 = Cmd.writeBytes.rawValue
        withUnsafeMutableBytes(of: &p.bytes) { buf in for (n, x) in bytes.enumerated() where n < buf.count { buf[n] = x } }
        return call(&p) != nil
    }

    // MARK: Fans and temperatures

    struct Fan: Equatable, Codable {
        var actual: Double, min: Double, max: Double, target: Double
        var manual: Bool
    }

    func fans() -> [Fan] {
        let n = Int(value("FNum") ?? 0)
        return (0..<n).compactMap { i in
            guard let a = value("F\(i)Ac") else { return nil }
            return Fan(actual: a, min: value("F\(i)Mn") ?? 0, max: value("F\(i)Mx") ?? 0,
                       target: value("F\(i)Tg") ?? 0, manual: value("F\(i)Md") == 1)
        }
    }

    /// Average of the CPU / GPU die sensors this Mac exposes (Apple silicon and Intel key names).
    private static let cpuKeys = ["Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b", "Tp0f", "Tp0j", "Tp0n",
                                  "Te05", "Te0L", "Te0P", "Te0S", "TC0P", "TC0D", "TC0E", "TC0F"]
    private static let gpuKeys = ["Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0f", "Tg0j", "TG0P", "TG0D"]
    private var cpuFound: [String]?, gpuFound: [String]?
    func cpuTemp() -> Double? { average(&cpuFound, Self.cpuKeys) }
    func gpuTemp() -> Double? { average(&gpuFound, Self.gpuKeys) }
    private func average(_ found: inout [String]?, _ keys: [String]) -> Double? {
        if found == nil { found = keys.filter { k in value(k).map { $0 > 5 && $0 < 130 } ?? false } }
        let v = found!.compactMap { value($0) }.filter { $0 > 5 && $0 < 130 }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}
