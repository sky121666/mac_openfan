import Foundation
import IOKit

public struct FanInfo {
    public var actualRPM: Double
    public var minRPM: Double
    public var maxRPM: Double
    public var mode: UInt8
}

public struct SMCError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Minimal AppleSMC adapter. The 80-byte SMCKeyData layout is kept as bytes,
/// so no C shim or fragile Swift struct packing is required.
public final class SMC: @unchecked Sendable {
    private var connection: io_connect_t = 0
    private let lock = NSRecursiveLock()

    public init() {}
    deinit { close() }

    public func open() throws {
        lock.lock(); defer { lock.unlock() }
        guard connection == 0 else { return }
        guard let matching = IOServiceMatching("AppleSMC") else {
            throw SMCError("无法创建 AppleSMC 匹配字典")
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { throw SMCError("找不到 AppleSMC") }
        let result = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard result == KERN_SUCCESS else {
            throw SMCError("打开 AppleSMC 失败：\(result)")
        }
    }

    public func close() {
        lock.lock(); defer { lock.unlock() }
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
    }

    public func temperature(_ key: String) throws -> Double {
        lock.lock(); defer { lock.unlock() }
        let info = try keyInfo(key)
        let bytes = try readBytes(key, info: info)
        let size = info.size, type = info.type
        switch (type, size) {
        case (0x666c7420, 4): // flt
            return Double(Float(bitPattern: word(bytes, 0)))
        case (0x66706532, 2): // fpe2
            return Double(bigEndian16(bytes)) / 4
        case (0x73703738, 2): // sp78
            return Double(Int16(bitPattern: bigEndian16(bytes))) / 256
        case (0x73703631, 2): // sp61
            return Double(Int16(bitPattern: bigEndian16(bytes))) / 2
        case (0x75693136, 2): // ui16
            return Double(bigEndian16(bytes))
        case (0x75693820, 1): // ui8
            return Double(bytes[0])
        default:
            throw SMCError("不支持的 SMC 类型 \(key)：0x\(String(type, radix: 16))/\(size)")
        }
    }

    public func fanInfo(_ index: Int) throws -> FanInfo {
        lock.lock(); defer { lock.unlock() }
        let actual = try temperature("F\(index)Ac")
        let minimum = try temperature("F\(index)Mn")
        let maximum = try temperature("F\(index)Mx")
        let (modeKey, modeInfo) = try modeKeyInfo(index)
        guard modeInfo.size == 1 || modeInfo.size == 2 else {
            throw SMCError("风扇模式键长度异常")
        }
        let bytes = try readBytes(modeKey, info: modeInfo)
        return FanInfo(actualRPM: actual, minRPM: minimum, maxRPM: maximum,
                       mode: modeInfo.size == 1 ? bytes[0] : bytes[1])
    }

    public func setMode(_ index: Int, _ mode: UInt8) throws {
        lock.lock(); defer { lock.unlock() }
        let (key, info) = try modeKeyInfo(index)
        let bytes: [UInt8]
        if info.size == 1 { bytes = [mode] }
        else if info.size == 2 { bytes = [0, mode] }
        else { throw SMCError("风扇模式键长度异常") }
        try write(key, info: info, bytes: bytes)
    }

    public func setTarget(_ index: Int, _ rpm: Double) throws {
        lock.lock(); defer { lock.unlock() }
        guard rpm.isFinite else { throw SMCError("风扇目标转速非有限值") }
        let key = "F\(index)Tg"
        let info = try keyInfo(key)
        let bytes: [UInt8]
        switch (info.type, info.size) {
        case (0x666c7420, 4):
            var value = Float(rpm)
            bytes = withUnsafeBytes(of: &value) { Array($0) }
        case (0x66706532, 2), (0x75693136, 2):
            let scale = info.type == 0x66706532 ? 4.0 : 1.0
            let value = Int32(max(0, min(65535, (rpm * scale).rounded())))
            bytes = [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
        default:
            throw SMCError("不支持的风扇目标类型")
        }
        try write(key, info: info, bytes: bytes)
    }

    private struct RawInfo { var size: Int, type: UInt32 }

    private func modeKeyInfo(_ index: Int) throws -> (String, RawInfo) {
        let upper = "F\(index)Md", lower = "F\(index)md"
        do { return (upper, try keyInfo(upper)) }
        catch {
            if let info = try? keyInfo(lower) { return (lower, info) }
            throw error
        }
    }

    private func keyNumber(_ key: String) throws -> UInt32 {
        let bytes = Array(key.utf8)
        guard bytes.count == 4 else { throw SMCError("SMC 键必须为 4 字符：\(key)") }
        return UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 |
            UInt32(bytes[2]) << 8 | UInt32(bytes[3])
    }

    private func word(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 |
            UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    private func bigEndian16(_ bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    }

    private func putWord(_ bytes: inout [UInt8], _ offset: Int, _ value: UInt32) {
        for i in 0..<4 { bytes[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
    }

    private func input(_ key: String) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 80)
        putWord(&bytes, 0, try keyNumber(key))
        return bytes
    }

    private func call(_ input: [UInt8], _ output: inout [UInt8]) -> Bool {
        var outputSize = output.count
        let result = input.withUnsafeBytes { inputRaw in
            output.withUnsafeMutableBytes { outputRaw in
                IOConnectCallStructMethod(connection, 2, inputRaw.baseAddress,
                                          inputRaw.count, outputRaw.baseAddress, &outputSize)
            }
        }
        return result == KERN_SUCCESS && output[40] == 0
    }

    private func keyInfo(_ key: String) throws -> RawInfo {
        var input = try input(key)
        input[42] = 9 // SMC_CMD_READ_KEYINFO
        var output = [UInt8](repeating: 0, count: 80)
        guard call(input, &output) else { throw SMCError("读取 \(key) 信息失败") }
        let size = Int(word(output, 28)), type = word(output, 32)
        guard size > 0 && size <= 32 else { throw SMCError("\(key) 数据长度异常") }
        return RawInfo(size: size, type: type)
    }

    private func readBytes(_ key: String, info: RawInfo) throws -> [UInt8] {
        var input = try input(key)
        putWord(&input, 28, UInt32(info.size))
        putWord(&input, 32, info.type)
        input[42] = 5 // SMC_CMD_READ_BYTES
        var output = [UInt8](repeating: 0, count: 80)
        guard call(input, &output) else { throw SMCError("读取 \(key) 失败") }
        return Array(output[48..<(48 + info.size)])
    }

    private func write(_ key: String, info: RawInfo, bytes: [UInt8]) throws {
        guard info.size == bytes.count else { throw SMCError("写入 \(key) 长度不匹配") }
        var input = try input(key)
        putWord(&input, 28, UInt32(info.size))
        putWord(&input, 32, info.type)
        input[42] = 6 // SMC_CMD_WRITE_BYTES
        input.replaceSubrange(48..<(48 + bytes.count), with: bytes)
        var output = [UInt8](repeating: 0, count: 80)
        guard call(input, &output) else { throw SMCError("写入 \(key) 失败") }
    }
}
