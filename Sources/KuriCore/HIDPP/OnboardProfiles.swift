import Foundation

/// Logitech onboard memory (feature 0x8100): profiles stored *inside the mouse*, so settings
/// work with no software running. This is what G HUB's "onboard memory mode" uses.
///
/// Functions: 0 getDescription, 1 setMode, 2 getMode, 3 setCurrentProfile, 4 getCurrentProfile,
/// 5 memoryRead(sector, offset) → 16 bytes, 6 memoryAddrWrite(sector, offset, length),
/// 7 memoryWrite(16 bytes), 8 memoryWriteEnd.
public struct OnboardDescription: Equatable, Sendable {
    public var memoryModel: UInt8
    public var profileFormat: UInt8
    public var macroFormat: UInt8
    public var profileCount: Int
    public var romProfileCount: Int
    public var buttonCount: Int
    public var sectorCount: Int
    public var sectorSize: Int

    public static func parse(_ p: [UInt8]) -> OnboardDescription? {
        guard p.count >= 9, let size = p.u16(at: 7) else { return nil }
        return OnboardDescription(memoryModel: p[0], profileFormat: p[1], macroFormat: p[2], profileCount: Int(p[3]),
                                  romProfileCount: Int(p[4]), buttonCount: Int(p[5]), sectorCount: Int(p[6]), sectorSize: Int(size))
    }
}

/// The parts of a profile sector KuriMouse understands (profile format 6/7, used by current
/// LIGHTSPEED gaming mice). Everything else in the sector is preserved byte-for-byte.
public struct OnboardProfile: Equatable, Sendable {
    public struct DPIStage: Equatable, Sendable {
        public var x: Int
        public var y: Int
        public var liftOff: UInt8
    }

    public static let supportedFormats: Set<UInt8> = [6, 7]
    static let reportRateOffset = 0
    static let defaultDPIIndexOffset = 1
    static let shiftDPIIndexOffset = 2
    static let dpiTableOffset = 4
    static let dpiEntrySize = 5
    static let dpiEntryCount = 5

    public var bytes: [UInt8]

    public init?(bytes: [UInt8], format: UInt8) {
        guard Self.supportedFormats.contains(format), bytes.count >= 0x30 else { return nil }
        self.bytes = bytes
    }

    /// Index into ReportRateInfo.extendedRatesHz (0 = 125 Hz … 6 = 8000 Hz).
    public var reportRateIndex: Int {
        get { Int(bytes[Self.reportRateOffset]) }
        set { bytes[Self.reportRateOffset] = UInt8(newValue) }
    }

    public var reportRateHz: Int? {
        ReportRateInfo.extendedRatesHz.indices.contains(reportRateIndex) ? ReportRateInfo.extendedRatesHz[reportRateIndex] : nil
    }

    public var defaultDPIIndex: Int {
        get { Int(bytes[Self.defaultDPIIndexOffset]) }
        set { bytes[Self.defaultDPIIndexOffset] = UInt8(clamping: newValue) }
    }

    /// Replace the DPI stage values (X and Y set together). Lift-off bytes are kept as they are.
    /// Stages beyond `values.count` are cleared, so the mouse cycles through only these.
    public mutating func setDPIStages(_ values: [Int]) {
        for i in 0..<Self.dpiEntryCount {
            let o = Self.dpiTableOffset + i * Self.dpiEntrySize
            let v = i < values.count ? UInt16(clamping: values[i]) : 0
            bytes[o] = UInt8(v & 0xFF)
            bytes[o + 1] = UInt8(v >> 8)
            bytes[o + 2] = UInt8(v & 0xFF)
            bytes[o + 3] = UInt8(v >> 8)
            if i >= values.count { bytes[o + 4] = 0 } else if bytes[o + 4] == 0 { bytes[o + 4] = 2 }
        }
        if defaultDPIIndex >= values.count { defaultDPIIndex = max(0, values.count - 1) }
    }

    public var dpiStages: [DPIStage] {
        (0..<Self.dpiEntryCount).compactMap { i in
            let o = Self.dpiTableOffset + i * Self.dpiEntrySize
            let x = Int(bytes[o]) | Int(bytes[o + 1]) << 8
            let y = Int(bytes[o + 2]) | Int(bytes[o + 3]) << 8
            guard x != 0, x != 0xFFFF else { return nil }
            return DPIStage(x: x, y: y, liftOff: bytes[o + 4])
        }
    }

    /// The sector's last two bytes are a CRC-16/CCITT-FALSE of everything before them.
    public var storedCRC: UInt16 { UInt16(bytes[bytes.count - 2]) << 8 | UInt16(bytes[bytes.count - 1]) }
    public var computedCRC: UInt16 { CRC16.ccittFalse(bytes.dropLast(2)) }
    public var crcIsValid: Bool { storedCRC == computedCRC }

    public mutating func updateCRC() {
        let crc = computedCRC
        bytes[bytes.count - 2] = UInt8(crc >> 8)
        bytes[bytes.count - 1] = UInt8(crc & 0xFF)
    }
}

public enum CRC16 {
    /// CRC-16/CCITT-FALSE: poly 0x1021, init 0xFFFF, no reflection, no final XOR.
    public static func ccittFalse<S: Sequence>(_ data: S) -> UInt16 where S.Element == UInt8 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }
}

public enum OnboardError: Error, CustomStringConvertible {
    case unsupportedFormat(UInt8)
    case crcMismatch(sector: Int)
    case verifyFailed
    case noActiveProfile
    case notApplied(expected: Int, live: Int)

    public var description: String {
        switch self {
        case let .unsupportedFormat(f): "this mouse uses profile format \(f), which KuriMouse can't edit safely yet"
        case let .crcMismatch(s): "profile sector \(s) failed its checksum; not touching it"
        case .verifyFailed: "the mouse didn't store the new profile correctly"
        case .noActiveProfile: "the mouse has no active onboard profile"
        case let .notApplied(expected, live): "saved in the mouse, but it is still running at \(live) DPI instead of \(expected); switch the mouse off and on to load it"
        }
    }
}

extension HIDPPDevice {
    public func onboardDescription() throws -> OnboardDescription? {
        guard has(.onboardProfiles) else { return nil }
        return OnboardDescription.parse(try call(.onboardProfiles, function: 0x0))
    }

    /// Sector number of the active profile (user profiles start at 0x0001; 0x0101+ are read-only factory profiles).
    public func currentProfileSector() throws -> Int {
        let p = try call(.onboardProfiles, function: 0x4)
        guard let s = p.u16(at: 0) else { throw OnboardError.noActiveProfile }
        return Int(s)
    }

    /// The DPI stage the mouse is using right now (0-based). Function 0xB of 0x8100.
    public func currentDPIStage() throws -> Int {
        Int(try call(.onboardProfiles, function: 0xB).first ?? 0)
    }

    /// Switch the mouse to a DPI stage of the active profile immediately (function 0xC of 0x8100).
    /// This is how the mouse's own DPI button changes stage; nothing is written to memory.
    public func setCurrentDPIStage(_ index: Int) throws {
        _ = try call(.onboardProfiles, function: 0xC, [UInt8(clamping: index)])
    }

    /// The DPI the sensor is using right now.
    public func liveDPI() throws -> Int? {
        try dpiInfo()?.current
    }

    public func readSector(_ sector: Int, size: Int) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: size)
        var offsets = Array(stride(from: 0, to: size - 16, by: 16))
        offsets.append(size - 16) // last chunk is aligned to the sector end
        for o in offsets {
            let chunk = try call(.onboardProfiles, function: 0x5, UInt16(sector).bigEndianBytes + UInt16(o).bigEndianBytes)
            for (i, b) in chunk.prefix(16).enumerated() where o + i < size { out[o + i] = b }
        }
        return out
    }

    public func writeSector(_ sector: Int, bytes: [UInt8]) throws {
        _ = try call(.onboardProfiles, function: 0x6, UInt16(sector).bigEndianBytes + [0, 0] + UInt16(bytes.count).bigEndianBytes)
        for start in stride(from: 0, to: bytes.count, by: 16) {
            var chunk = Array(bytes[start..<min(start + 16, bytes.count)])
            if chunk.count < 16 { chunk += [UInt8](repeating: 0, count: 16 - chunk.count) }
            _ = try call(.onboardProfiles, function: 0x7, chunk)
        }
        _ = try call(.onboardProfiles, function: 0x8)
    }

    public func activeOnboardProfile() throws -> (sector: Int, profile: OnboardProfile, description: OnboardDescription)? {
        guard let desc = try onboardDescription() else { return nil }
        let sector = try currentProfileSector()
        let bytes = try readSector(sector, size: desc.sectorSize)
        guard let profile = OnboardProfile(bytes: bytes, format: desc.profileFormat) else {
            throw OnboardError.unsupportedFormat(desc.profileFormat)
        }
        return (sector, profile, desc)
    }

    /// What to change in the active onboard profile. nil = leave as is.
    public struct OnboardChanges: Sendable, Equatable {
        public var reportRateHz: Int?
        public var dpiStages: [Int]?
        public var defaultDPIIndex: Int?
        public init(reportRateHz: Int? = nil, dpiStages: [Int]? = nil, defaultDPIIndex: Int? = nil) {
            self.reportRateHz = reportRateHz
            self.dpiStages = dpiStages
            self.defaultDPIIndex = defaultDPIIndex
        }
    }

    /// Apply changes to the active onboard profile.
    /// Safety: refuses factory (read-only) sectors and sectors with a bad checksum, saves a backup
    /// of the original bytes first, writes, reads back and compares, then re-selects the profile
    /// so the mouse applies it. Returns the backup file URL.
    @discardableResult
    public func applyOnboardChanges(_ changes: OnboardChanges, backupDirectory: URL) throws -> URL {
        guard let (sector, original, desc) = try activeOnboardProfile() else { throw OnboardError.noActiveProfile }
        guard sector >= 1, sector < 0x100 else { throw OnboardError.noActiveProfile } // never write factory ROM sectors
        guard original.crcIsValid else { throw OnboardError.crcMismatch(sector: sector) }

        var updated = original
        if let hz = changes.reportRateHz {
            guard let index = ReportRateInfo.extendedRatesHz.firstIndex(of: hz) else { throw HIDPPError.invalidResponse("unsupported rate \(hz)") }
            updated.reportRateIndex = index
        }
        if let stages = changes.dpiStages {
            // Same number of stages as the mouse already has: how an unused slot is marked isn't verified.
            guard stages.count == original.dpiStages.count, stages.allSatisfy({ (50...65_000).contains($0) }) else {
                throw HIDPPError.invalidResponse("DPI stages out of range")
            }
            updated.setDPIStages(stages)
        }
        if let i = changes.defaultDPIIndex {
            guard i >= 0, i < updated.dpiStages.count else { throw HIDPPError.invalidResponse("default stage out of range") }
            updated.defaultDPIIndex = i
        }
        updated.updateCRC()

        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = backupDirectory.appendingPathComponent("profile-sector\(sector)-\(stamp).bin")
        try Data(original.bytes).write(to: backup)
        if updated.bytes == original.bytes { return backup }

        try writeSector(sector, bytes: updated.bytes)
        let check = try readSector(sector, size: desc.sectorSize)
        guard check == updated.bytes else { throw OnboardError.verifyFailed }
        _ = try call(.onboardProfiles, function: 0x3, UInt16(sector).bigEndianBytes) // reload active profile

        // Saving doesn't change the stage the mouse is currently running, so switch to the chosen
        // start stage now and confirm the sensor picked up the new value.
        if changes.dpiStages != nil || changes.defaultDPIIndex != nil {
            let stage = updated.defaultDPIIndex
            try setCurrentDPIStage(stage)
            let expected = updated.dpiStages[stage].x
            var live = try liveDPI()
            if live != expected { // give the sensor a moment, then check once more
                Thread.sleep(forTimeInterval: 0.15)
                live = try liveDPI()
            }
            guard live == expected else { throw OnboardError.notApplied(expected: expected, live: live ?? 0) }
        }
        return backup
    }

    @discardableResult
    public func setOnboardReportRate(hz: Int, backupDirectory: URL) throws -> URL {
        try applyOnboardChanges(OnboardChanges(reportRateHz: hz), backupDirectory: backupDirectory)
    }
}
