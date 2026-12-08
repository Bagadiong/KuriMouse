import Foundation

/// A Logitech HID++ 2.0 device (a mouse behind a receiver, or one plugged in directly).
/// All calls block, so run them off the main thread.
public final class HIDPPDevice: @unchecked Sendable {
    public let transport: HIDPPTransport
    public let deviceIndex: UInt8
    private var featureIndexCache: [UInt16: UInt8] = [0x0000: 0x00]
    private let cacheLock = NSLock()

    public init(transport: HIDPPTransport, deviceIndex: UInt8) {
        self.transport = transport
        self.deviceIndex = deviceIndex
    }

    // MARK: Root (0x0000)

    /// Ping. Returns the HID++ protocol version, e.g. (4, 2). Throws if nothing answers.
    public func protocolVersion(timeout: TimeInterval = 1.0) throws -> (major: UInt8, minor: UInt8) {
        let r = try transport.request(deviceIndex: deviceIndex, featureIndex: 0x00, function: 0x1, parameters: [0, 0, 0x5A], timeout: timeout)
        guard r.parameters.count >= 2 else { throw HIDPPError.invalidResponse("ping") }
        return (r.parameters[0], r.parameters[1])
    }

    /// Feature index for a feature ID, or nil if the device lacks it.
    public func featureIndex(_ id: UInt16) throws -> UInt8? {
        cacheLock.lock()
        if let cached = featureIndexCache[id] { cacheLock.unlock(); return cached == 0xFF ? nil : cached }
        cacheLock.unlock()
        let r = try transport.request(deviceIndex: deviceIndex, featureIndex: 0x00, function: 0x0, parameters: id.bigEndianBytes)
        let index = r.parameters.first ?? 0
        cacheLock.lock()
        featureIndexCache[id] = index == 0 ? 0xFF : index
        cacheLock.unlock()
        return index == 0 ? nil : index
    }

    public func featureIndex(_ f: HIDPPFeature) throws -> UInt8? { try featureIndex(f.rawValue) }

    /// Call a function of a feature by feature ID.
    @discardableResult
    public func call(_ feature: UInt16, function: UInt8, _ params: [UInt8] = []) throws -> [UInt8] {
        guard let idx = try featureIndex(feature) else { throw HIDPPError.featureNotSupported(feature) }
        return try transport.request(deviceIndex: deviceIndex, featureIndex: idx, function: function, parameters: params).parameters
    }

    @discardableResult
    public func call(_ feature: HIDPPFeature, function: UInt8, _ params: [UInt8] = []) throws -> [UInt8] {
        try call(feature.rawValue, function: function, params)
    }

    public func has(_ feature: HIDPPFeature) -> Bool { (try? featureIndex(feature)) != nil }

    // MARK: Feature set (0x0001)

    public func featureTable() throws -> [HIDPPFeatureEntry] {
        let count = Int(try call(.featureSet, function: 0x0).first ?? 0)
        var entries = [HIDPPFeatureEntry(index: 0, id: 0x0000, type: 0, version: 0)]
        guard count > 0 else { return entries }
        for i in 1...count {
            let p = try call(.featureSet, function: 0x1, [UInt8(i)])
            guard let id = p.u16(at: 0) else { continue }
            let entry = HIDPPFeatureEntry(index: UInt8(i), id: id, type: p.count > 2 ? p[2] : 0, version: p.count > 3 ? p[3] : 0)
            entries.append(entry)
            cacheLock.lock()
            featureIndexCache[id] = UInt8(i)
            cacheLock.unlock()
        }
        return entries
    }

    // MARK: Device name (0x0005)

    public func name() throws -> String {
        let length = Int(try call(.deviceName, function: 0x0).first ?? 0)
        var bytes: [UInt8] = []
        while bytes.count < length {
            let chunk = try call(.deviceName, function: 0x1, [UInt8(bytes.count)])
            if chunk.isEmpty { break }
            bytes.append(contentsOf: chunk.prefix(length - bytes.count))
        }
        return String(decoding: bytes.filter { $0 != 0 }, as: UTF8.self)
    }

    // MARK: Firmware version (0x0003)

    public func firmwareVersions() throws -> [String] {
        let count = Int(try call(.deviceFWVersion, function: 0x0).first ?? 0)
        var result: [String] = []
        for e in 0..<count {
            let p = try call(.deviceFWVersion, function: 0x1, [UInt8(e)])
            guard p.count >= 8 else { continue }
            let kind = ["Main app", "Bootloader", "Hardware", "Touchpad", "Optical sensor", "Softdevice", "RF", "Other"]
            let type = Int(p[0] & 0x0F)
            let prefix = String(decoding: p[1...3].filter { $0 >= 0x20 }, as: UTF8.self)
            let ver = String(format: "%@%02X.%02X_B%04X", prefix, p[4], p[5], Int(p.u16(at: 6) ?? 0))
            result.append("\(type < kind.count ? kind[type] : "Entity \(type)"): \(ver)")
        }
        return result
    }

    // MARK: Battery (0x1004 unified, 0x1000 status, 0x1001 voltage)

    public func battery() throws -> BatteryStatus? {
        if has(.unifiedBattery) {
            let p = try call(.unifiedBattery, function: 0x1)
            guard p.count >= 4 else { return nil }
            let percent: Int? = p[0] > 0 ? Int(p[0]) : nil
            return BatteryStatus(percent: percent, level: BatteryStatus.Level(unifiedBitmask: p[1]), charging: BatteryStatus.Charging(unified: p[2]))
        }
        if has(.batteryStatus) {
            let p = try call(.batteryStatus, function: 0x0)
            guard p.count >= 3 else { return nil }
            return BatteryStatus(percent: Int(p[0]), level: nil, charging: BatteryStatus.Charging(legacy: p[2]))
        }
        if has(.batteryVoltage) {
            let p = try call(.batteryVoltage, function: 0x0)
            guard p.count >= 3, let mv = p.u16(at: 0) else { return nil }
            let charging: BatteryStatus.Charging = (p[2] & 0x80) != 0 ? .charging : .discharging
            return BatteryStatus(percent: BatteryStatus.estimatePercent(millivolts: Int(mv)), level: nil, charging: charging, millivolts: Int(mv))
        }
        return nil
    }

    // MARK: DPI (0x2201)

    public func dpiInfo() throws -> DPIInfo? {
        if has(.extendedAdjustableDPI) { return try extendedDPIInfo() }
        guard has(.adjustableDPI) else { return nil }
        let list = try call(.adjustableDPI, function: 0x1, [0])
        let current = try call(.adjustableDPI, function: 0x2, [0])
        guard current.count >= 3, let dpi = current.u16(at: 1) else { return nil }
        let def = current.u16(at: 3).flatMap { $0 == 0 ? nil : Int($0) }
        return DPIInfo(current: Int(dpi), defaultDPI: def, supported: DPIInfo.Supported.parse(Array(list.dropFirst())))
    }

    /// 0x2202: fn2 getSensorDpiRanges(sensor, direction, page) streams the range list 13 bytes per
    /// page; fn5 getSensorDpiParameters(sensor) → sensor, x, defaultX, y, defaultY, lift-off.
    func extendedDPIInfo() throws -> DPIInfo? {
        var stream: [UInt8] = []
        for page in 0..<8 {
            let p = try call(.extendedAdjustableDPI, function: 0x2, [0, 0, UInt8(page)])
            guard p.count > 3 else { break }
            stream += p[3...]
            // Stop once the 0x0000 terminator has arrived (aligned on value boundaries).
            if stride(from: 0, to: stream.count - 1, by: 2).contains(where: { stream.u16(at: $0) == 0 }) { break }
        }
        let current = try call(.extendedAdjustableDPI, function: 0x5, [0])
        guard current.count >= 5, let x = current.u16(at: 1) else { return nil }
        let def = current.u16(at: 3).flatMap { $0 == 0 ? nil : Int($0) }
        return DPIInfo(current: Int(x), defaultDPI: def, supported: DPIInfo.Supported.parse(stream))
    }

    public func setDPI(_ dpi: Int) throws {
        _ = try call(.adjustableDPI, function: 0x3, [0] + UInt16(clamping: dpi).bigEndianBytes)
    }

    // MARK: Report rate (0x8061 extended, 0x8060 classic)

    public func reportRateInfo() throws -> ReportRateInfo? {
        if has(.extendedReportRate) {
            let list = try call(.extendedReportRate, function: 0x1)
            let current = try call(.extendedReportRate, function: 0x2)
            guard let flags = list.u16(at: 0), let cur = current.first else { return nil }
            let supported = ReportRateInfo.extendedRatesHz.indices.filter { flags & (1 << $0) != 0 }.map { ReportRateInfo.extendedRatesHz[$0] }
            let hz = Int(cur) < ReportRateInfo.extendedRatesHz.count ? ReportRateInfo.extendedRatesHz[Int(cur)] : 0
            return ReportRateInfo(currentHz: hz, supportedHz: supported, isExtended: true)
        }
        if has(.reportRate) {
            let list = try call(.reportRate, function: 0x0)
            let current = try call(.reportRate, function: 0x1)
            guard let flags = list.first, let ms = current.first, ms > 0 else { return nil }
            let supported = (0..<8).filter { flags & (1 << $0) != 0 }.map { 1000 / ($0 + 1) }
            return ReportRateInfo(currentHz: 1000 / Int(ms), supportedHz: supported.sorted(), isExtended: false)
        }
        return nil
    }

    public func setReportRate(hz: Int) throws {
        if has(.extendedReportRate) {
            guard let i = ReportRateInfo.extendedRatesHz.firstIndex(of: hz) else { throw HIDPPError.invalidResponse("unsupported rate \(hz)") }
            _ = try call(.extendedReportRate, function: 0x3, [UInt8(i)])
        } else {
            guard hz > 0, 1000 % hz == 0 else { throw HIDPPError.invalidResponse("unsupported rate \(hz)") }
            _ = try call(.reportRate, function: 0x2, [UInt8(1000 / hz)])
        }
    }

    // MARK: Onboard profiles (0x8100)

    public func onboardMode() throws -> OnboardMode? {
        guard has(.onboardProfiles) else { return nil }
        let p = try call(.onboardProfiles, function: 0x2)
        return OnboardMode(rawValue: p.first ?? 0) ?? .unknown
    }
}

// MARK: - Value types

public enum OnboardMode: UInt8, Sendable {
    case unknown = 0, onboard = 1, host = 2
    public var label: String {
        switch self {
        case .onboard: "Onboard memory (settings stored in the mouse)"
        case .host: "Host mode (software controls the mouse)"
        case .unknown: "Unknown"
        }
    }
}

public struct BatteryStatus: Equatable, Sendable {
    public enum Level: String, Sendable { case critical, low, good, full }
    public enum Charging: String, Sendable { case discharging, charging, chargingSlow, full, error, unknown }

    public var percent: Int?
    public var level: Level?
    public var charging: Charging
    public var millivolts: Int?

    public init(percent: Int?, level: Level?, charging: Charging, millivolts: Int? = nil) {
        self.percent = percent
        self.level = level
        self.charging = charging
        self.millivolts = millivolts
    }

    public var label: String {
        var s = percent.map { "\($0)%" } ?? level.map { $0.rawValue.capitalized } ?? "Unknown"
        switch charging {
        case .charging, .chargingSlow: s += ", charging"
        case .full: s += ", fully charged"
        case .error: s += ", charging error"
        default: break
        }
        return s
    }
}

extension BatteryStatus.Level {
    init?(unifiedBitmask b: UInt8) {
        if b & 0x08 != 0 { self = .full } else if b & 0x04 != 0 { self = .good } else if b & 0x02 != 0 { self = .low } else if b & 0x01 != 0 { self = .critical } else { return nil }
    }
}

extension BatteryStatus.Charging {
    init(unified v: UInt8) {
        switch v {
        case 0: self = .discharging
        case 1: self = .charging
        case 2: self = .chargingSlow
        case 3: self = .full
        case 4: self = .error
        default: self = .unknown
        }
    }

    init(legacy v: UInt8) {
        switch v {
        case 0: self = .discharging
        case 1, 2: self = .charging
        case 3: self = .full
        default: self = .error
        }
    }
}

extension BatteryStatus {
    /// Rough Li-ion discharge curve (3.5 V empty, 4.2 V full).
    static func estimatePercent(millivolts mv: Int) -> Int {
        let table: [(Int, Int)] = [(4186, 100), (4067, 90), (3989, 80), (3922, 70), (3859, 60), (3811, 50), (3778, 40), (3751, 30), (3717, 20), (3671, 10), (3646, 5), (3500, 0)]
        for (i, (v, p)) in table.enumerated() where mv >= v {
            guard i > 0 else { return 100 }
            let (v0, p0) = table[i - 1]
            return p + (p0 - p) * (mv - v) / max(1, v0 - v)
        }
        return 0
    }
}

public struct DPIInfo: Equatable, Sendable {
    public struct Range: Equatable, Sendable {
        public var min: Int
        public var max: Int
        public var step: Int
        public init(min: Int, max: Int, step: Int) {
            self.min = min
            self.max = max
            self.step = step
        }
    }

    public enum Supported: Equatable, Sendable {
        case list([Int])
        case ranges([Range])

        /// DPI list format (0x2201 and 0x2202): big-endian u16 values ending in 0. A value with the
        /// top 3 bits set (0xE000) is a step: "from the previous value to the next, in steps of (value & 0x1FFF)".
        public static func parse(_ bytes: [UInt8]) -> Supported {
            var values: [Int] = []
            var ranges: [Range] = []
            var i = 0
            while let v = bytes.u16(at: i), v != 0 {
                if v >> 13 == 0x7, let prev = values.last, let next = bytes.u16(at: i + 2), next != 0 {
                    ranges.append(Range(min: prev, max: Int(next), step: Int(v & 0x1FFF)))
                    values.append(Int(next))
                    i += 4
                    continue
                }
                values.append(Int(v))
                i += 2
            }
            return ranges.isEmpty ? .list(values) : .ranges(ranges)
        }

        public var minimum: Int? {
            switch self {
            case let .list(v): v.min()
            case let .ranges(r): r.map(\.min).min()
            }
        }

        public var maximum: Int? {
            switch self {
            case let .list(v): v.max()
            case let .ranges(r): r.map(\.max).max()
            }
        }

        /// Nearest DPI the sensor accepts (respects each range's step size).
        public func snap(_ value: Int) -> Int {
            switch self {
            case let .list(v):
                return v.min(by: { abs($0 - value) < abs($1 - value) }) ?? value
            case let .ranges(r):
                guard let lo = minimum, let hi = maximum else { return value }
                let v = Swift.min(Swift.max(value, lo), hi)
                guard let seg = r.first(where: { v >= $0.min && v <= $0.max }) else { return v }
                let steps = Int((Double(v - seg.min) / Double(seg.step)).rounded())
                return Swift.min(seg.min + steps * seg.step, seg.max)
            }
        }

        public var label: String {
            switch self {
            case let .list(v): v.map(String.init).joined(separator: ", ")
            case let .ranges(r):
                "\(minimum ?? 0)–\(maximum ?? 0) (steps " + r.map { "\($0.step)" }.joined(separator: "/") + ")"
            }
        }
    }

    public var current: Int
    public var defaultDPI: Int?
    public var supported: Supported
}

public struct ReportRateInfo: Equatable, Sendable {
    /// 0x8061 rate index → Hz (8 ms, 4 ms, 2 ms, 1 ms, 500 µs, 250 µs, 125 µs).
    public static let extendedRatesHz = [125, 250, 500, 1000, 2000, 4000, 8000]
    public var currentHz: Int
    public var supportedHz: [Int]
    public var isExtended: Bool
}
