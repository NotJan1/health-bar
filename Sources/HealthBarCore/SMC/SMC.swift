import Foundation
import IOKit

/// Raw SMC (System Management Controller) access over IOKit.
///
/// The `SMCParamStruct` layout and the read protocol below are adapted from the
/// long-standing open-source reverse engineering of `AppleSMC`, as published in
/// beltex/SMCKit and exelban/stats (both MIT licensed).
///
/// Reading SMC keys needs no elevated privileges; only *writing* them does. This
/// file never writes.
public final class SMC {
    public static let shared = SMC()

    private var connection: io_connect_t = 0
    private let lock = NSLock()

    /// Cache of key metadata. Key lookups are relatively expensive and the
    /// metadata never changes for the life of the process.
    private var infoCache: [UInt32: SMCKeyInfoData] = [:]

    private init() {
        open()
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    public var isAvailable: Bool {
        lock.lock(); defer { lock.unlock() }
        return connection != 0
    }

    private func open() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        var conn: io_connect_t = 0
        let result = IOServiceOpen(service, mach_task_self_, 0, &conn)
        guard result == kIOReturnSuccess else { return }
        connection = conn
    }

    // MARK: - Low-level call

    private func call(_ input: inout SMCParamStruct, _ output: inout SMCParamStruct) -> kern_return_t {
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        return IOConnectCallStructMethod(
            connection,
            UInt32(Selector.handleYPCEvent.rawValue),
            &input,
            MemoryLayout<SMCParamStruct>.stride,
            &output,
            &outputSize
        )
    }

    private enum Selector: Int {
        case handleYPCEvent = 2
        case readKey = 5
        case getKeyFromIndex = 8
        case getKeyInfo = 9
    }

    // MARK: - Key metadata

    private func keyInfo(_ key: UInt32) -> SMCKeyInfoData? {
        if let cached = infoCache[key] { return cached }

        var input = SMCParamStruct()
        var output = SMCParamStruct()
        input.key = key
        input.data8 = UInt8(Selector.getKeyInfo.rawValue)

        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }
        infoCache[key] = output.keyInfo
        return output.keyInfo
    }

    // MARK: - Public reads

    /// Reads a key and returns its raw bytes plus the SMC's declared type.
    public func readRaw(_ key: String) -> (bytes: [UInt8], type: String)? {
        lock.lock(); defer { lock.unlock() }
        guard connection != 0 else { return nil }

        let code = UInt32(fourCharCode: key)
        guard let info = keyInfo(code), info.dataSize > 0 else { return nil }

        var input = SMCParamStruct()
        var output = SMCParamStruct()
        input.key = code
        input.keyInfo = info
        input.data8 = UInt8(Selector.readKey.rawValue)

        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }

        let size = min(Int(info.dataSize), 32)
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
        return (bytes, info.dataType.fourCharString)
    }

    /// Reads a key and decodes it to a `Double` using the SMC's declared type.
    public func readValue(_ key: String) -> Double? {
        guard let raw = readRaw(key) else { return nil }
        return SMC.decode(bytes: raw.bytes, type: raw.type)
    }

    /// Number of keys this SMC exposes.
    public func keyCount() -> Int? {
        guard let raw = readRaw("#KEY"), raw.bytes.count >= 4 else { return nil }
        return Int(UInt32(bigEndian: raw.bytes))
    }

    /// The key at `index` in the SMC's internal key table. Used to enumerate
    /// every key this particular chip exposes, rather than guessing from a
    /// hardcoded per-generation table.
    public func key(at index: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard connection != 0 else { return nil }

        var input = SMCParamStruct()
        var output = SMCParamStruct()
        input.data8 = UInt8(Selector.getKeyFromIndex.rawValue)
        input.data32 = UInt32(index)

        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }
        return output.key.fourCharString
    }

    /// Every key the SMC exposes, in table order.
    public func allKeys() -> [String] {
        guard let count = keyCount() else { return [] }
        return (0..<count).compactMap { key(at: $0) }
    }

    // MARK: - Decoding

    public static func decode(bytes: [UInt8], type: String) -> Double? {
        guard !bytes.isEmpty else { return nil }

        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(littleEndian: bytes)
            return Double(Float(bitPattern: bits))

        case "ui8 ", "ui16", "ui32", "ui64":
            return Double(UInt64(bigEndian: bytes))

        case "si8 ":
            return Double(Int8(bitPattern: bytes[0]))

        case "si16":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bigEndian: bytes)))

        case "sp78":
            guard bytes.count >= 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bigEndian: bytes))) / 256.0

        case "fp88":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bigEndian: bytes)) / 256.0

        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bigEndian: bytes)) / 4.0

        case "flag":
            return bytes[0] != 0 ? 1 : 0

        default:
            return nil
        }
    }
}

// MARK: - Struct layout

/// 32 raw bytes returned by an SMC read.
typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}

/// Mirrors the C `SMCKeyData_t` (80 bytes). The explicit `padding` field exists
/// only to make Swift's layout match C's, since `SMCKeyInfoData` is 9 bytes in
/// Swift but occupies 12 in C. `SMCProbe.verifyLayout()` asserts the total.
struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
}

// MARK: - FourCC helpers

extension UInt32 {
    init(fourCharCode: String) {
        var result: UInt32 = 0
        for byte in fourCharCode.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        self = result
    }

    var fourCharString: String {
        let bytes = [
            UInt8((self >> 24) & 0xFF),
            UInt8((self >> 16) & 0xFF),
            UInt8((self >> 8) & 0xFF),
            UInt8(self & 0xFF)
        ]
        return String(decoding: bytes, as: UTF8.self)
    }

    init(bigEndian bytes: [UInt8]) {
        var result: UInt32 = 0
        for byte in bytes.prefix(4) { result = (result << 8) | UInt32(byte) }
        self = result
    }

    init(littleEndian bytes: [UInt8]) {
        var result: UInt32 = 0
        for (i, byte) in bytes.prefix(4).enumerated() { result |= UInt32(byte) << (8 * i) }
        self = result
    }
}

extension UInt16 {
    init(bigEndian bytes: [UInt8]) {
        var result: UInt16 = 0
        for byte in bytes.prefix(2) { result = (result << 8) | UInt16(byte) }
        self = result
    }
}

extension UInt64 {
    init(bigEndian bytes: [UInt8]) {
        var result: UInt64 = 0
        for byte in bytes.prefix(8) { result = (result << 8) | UInt64(byte) }
        self = result
    }
}
