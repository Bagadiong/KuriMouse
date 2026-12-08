import Foundation

/// Logitech HID++ wire format. Pure value code with no I/O, so it is unit-testable.
///
/// Every HID++ message is a HID report:
///   byte 0  report ID   (0x10 short = 7 bytes, 0x11 long = 20 bytes, 0x12 very long = 64 bytes)
///   byte 1  device index (0xFF = directly connected device / receiver, 1...6 = device paired to a receiver)
///   byte 2  feature index (HID++ 2.0) or sub-ID (HID++ 1.0)
///   byte 3  high nibble = function, low nibble = software ID (HID++ 2.0)
///   bytes 4...  parameters
public enum HIDPPReportID: UInt8, Sendable {
    case short = 0x10
    case long = 0x11
    case veryLong = 0x12

    public var length: Int {
        switch self {
        case .short: 7
        case .long: 20
        case .veryLong: 64
        }
    }

    public var parameterCapacity: Int { length - 4 }
}

public struct HIDPPMessage: Equatable, Sendable, CustomStringConvertible {
    public var reportID: HIDPPReportID
    public var deviceIndex: UInt8
    public var featureIndex: UInt8
    public var functionAndSoftwareID: UInt8
    public var parameters: [UInt8]

    public var function: UInt8 { functionAndSoftwareID >> 4 }
    public var softwareID: UInt8 { functionAndSoftwareID & 0x0F }

    public init(reportID: HIDPPReportID, deviceIndex: UInt8, featureIndex: UInt8, function: UInt8, softwareID: UInt8, parameters: [UInt8] = []) {
        self.reportID = reportID
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.functionAndSoftwareID = (function << 4) | (softwareID & 0x0F)
        self.parameters = parameters
    }

    init(reportID: HIDPPReportID, deviceIndex: UInt8, featureIndex: UInt8, functionAndSoftwareID: UInt8, parameters: [UInt8]) {
        self.reportID = reportID
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.functionAndSoftwareID = functionAndSoftwareID
        self.parameters = parameters
    }

    /// Serialize to the exact report bytes, including the report ID, padded with zeros.
    public func encoded() -> [UInt8] {
        var bytes = [reportID.rawValue, deviceIndex, featureIndex, functionAndSoftwareID]
        bytes.append(contentsOf: parameters.prefix(reportID.parameterCapacity))
        if bytes.count < reportID.length {
            bytes.append(contentsOf: repeatElement(0, count: reportID.length - bytes.count))
        }
        return bytes
    }

    /// Parse raw input-report bytes (report ID first). Returns nil for non-HID++ reports.
    public static func decode(_ bytes: [UInt8]) -> HIDPPMessage? {
        guard bytes.count >= 4, let rid = HIDPPReportID(rawValue: bytes[0]) else { return nil }
        let end = min(bytes.count, rid.length)
        return HIDPPMessage(
            reportID: rid,
            deviceIndex: bytes[1],
            featureIndex: bytes[2],
            functionAndSoftwareID: bytes[3],
            parameters: Array(bytes[4..<end])
        )
    }

    /// HID++ 2.0 error reply: feature index 0xFF, then original feature index, original function byte, error code.
    public var isHIDPP20Error: Bool { featureIndex == 0xFF }
    /// HID++ 1.0 error reply (sub-ID 0x8F), returned by receivers and HID++ 1.0 devices.
    public var isHIDPP10Error: Bool { featureIndex == 0x8F }

    /// True if `self` is the reply (or error reply) to `request`.
    public func answers(_ request: HIDPPMessage) -> Bool {
        guard deviceIndex == request.deviceIndex else { return false }
        if isHIDPP20Error || isHIDPP10Error {
            return parameters.count >= 1
                && functionAndSoftwareID == request.featureIndex
                && parameters[0] == request.functionAndSoftwareID
        }
        return featureIndex == request.featureIndex && functionAndSoftwareID == request.functionAndSoftwareID
    }

    /// Error code of an error reply, if this is one.
    public var errorCode: UInt8? {
        guard (isHIDPP20Error || isHIDPP10Error), parameters.count >= 2 else { return nil }
        return parameters[1]
    }

    public var description: String {
        encoded().map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}

public enum HIDPPError: Error, CustomStringConvertible, Equatable {
    case deviceError(code: UInt8, hidpp20: Bool)
    case timeout
    case notOpen
    case sendFailed(Int32)
    case openFailed(Int32)
    case featureNotSupported(UInt16)
    case invalidResponse(String)

    public var description: String {
        switch self {
        case let .deviceError(code, hidpp20):
            let name = hidpp20 ? HIDPPError.hidpp20Names[code] : HIDPPError.hidpp10Names[code]
            return "device error 0x\(String(format: "%02X", code)) (\(name ?? "unknown"))"
        case .timeout: return "no reply from device (it may be asleep, off, or out of range)"
        case .notOpen: return "device is not open"
        case let .sendFailed(r): return "sending to device failed (IOReturn 0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case let .openFailed(r):
            if UInt32(bitPattern: r) == 0xE00002E2 {
                return "macOS refused access (Input Monitoring permission needed)"
            }
            return "opening device failed (IOReturn 0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case let .featureNotSupported(f): return "feature 0x\(String(format: "%04X", f)) not supported by this device"
        case let .invalidResponse(s): return "invalid response: \(s)"
        }
    }

    static let hidpp20Names: [UInt8: String] = [
        0x01: "unknown", 0x02: "invalid argument", 0x03: "out of range", 0x04: "hardware error",
        0x05: "logitech internal", 0x06: "invalid feature index", 0x07: "invalid function",
        0x08: "busy", 0x09: "unsupported",
    ]
    static let hidpp10Names: [UInt8: String] = [
        0x01: "invalid sub-ID", 0x02: "invalid address", 0x03: "invalid value", 0x04: "connect fail",
        0x05: "too many devices", 0x06: "already exists", 0x07: "busy", 0x08: "unknown device",
        0x09: "resource error", 0x0A: "request unavailable", 0x0B: "invalid param value", 0x0C: "wrong PIN code",
    ]
}

/// Big-endian helpers used by every HID++ feature.
extension Array where Element == UInt8 {
    func u16(at i: Int) -> UInt16? {
        guard i + 1 < count else { return nil }
        return UInt16(self[i]) << 8 | UInt16(self[i + 1])
    }
}

extension UInt16 {
    var bigEndianBytes: [UInt8] { [UInt8(self >> 8), UInt8(self & 0xFF)] }
}
