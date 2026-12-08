import Foundation

/// HID++ 2.0 feature IDs KuriMouse knows about. A device reports which ones it has;
/// each gets a per-device "feature index" used in requests.
/// IDs come from public community documentation (Solaar, libratbag, Linux hid-logitech-hidpp).
public enum HIDPPFeature: UInt16, CaseIterable, Sendable {
    case root = 0x0000
    case featureSet = 0x0001
    case featureInfo = 0x0002
    case deviceFWVersion = 0x0003
    case deviceUnitID = 0x0004
    case deviceName = 0x0005
    case deviceGroups = 0x0006
    case deviceFriendlyName = 0x0007
    case keepAlive = 0x0008
    case configChange = 0x0020
    case uniqueRandomID = 0x0021
    case targetSoftware = 0x0030
    case wirelessSignalStrength = 0x0080
    case dfuControlLegacy = 0x00C0
    case dfuControlUnsigned = 0x00C1
    case dfuControlSigned = 0x00C2
    case dfuControl = 0x00C3
    case dfu = 0x00D0
    case batteryStatus = 0x1000
    case batteryVoltage = 0x1001
    case unifiedBattery = 0x1004
    case chargingControl = 0x1010
    case ledControl = 0x1300
    case forcePairing = 0x1500
    case changeHost = 0x1814
    case hostsInfo = 0x1815
    case backlight2 = 0x1982
    case reprogControlsV4 = 0x1B04
    case reportHIDUsage = 0x1BC0
    case persistentRemappableAction = 0x1C00
    case wirelessDeviceStatus = 0x1D4B
    case remainingPairing = 0x1DF0
    case firmwareProperties = 0x1F1F
    case adcMeasurement = 0x1F20
    case leftRightSwap = 0x2001
    case swapButtonCancel = 0x2005
    case pointerAxisOrientation = 0x2006
    case verticalScrolling = 0x2100
    case smartShift = 0x2110
    case smartShiftEnhanced = 0x2111
    case hiResScrolling = 0x2120
    case hiResWheel = 0x2121
    case lowResWheel = 0x2130
    case thumbWheel = 0x2150
    case mousePointer = 0x2200
    case adjustableDPI = 0x2201
    case extendedAdjustableDPI = 0x2202
    case pointerSpeed = 0x2205
    case angleSnapping = 0x2230
    case surfaceTuning = 0x2240
    case xyStats = 0x2250
    case wheelStats = 0x2251
    case hybridTracking = 0x2400
    case gestures2 = 0x6501
    case gKeys = 0x8010
    case mKeys = 0x8020
    case mr = 0x8030
    case brightnessControl = 0x8040
    case reportRate = 0x8060
    case extendedReportRate = 0x8061
    case colorLEDEffects = 0x8070
    case rgbEffects = 0x8071
    case perKeyLighting = 0x8080
    case onboardProfiles = 0x8100
    case mouseButtonSpy = 0x8110
    case latencyMonitoring = 0x8111
    case gamingAttachments = 0x8120
    case forceFeedback = 0x8123
    case sidetone = 0x8300
    case equalizer = 0x8310
    case headsetOut = 0x8320

    public var name: String {
        switch self {
        case .root: "Root"
        case .featureSet: "Feature set"
        case .featureInfo: "Feature info"
        case .deviceFWVersion: "Firmware version"
        case .deviceUnitID: "Unit ID"
        case .deviceName: "Device name"
        case .deviceGroups: "Device groups"
        case .deviceFriendlyName: "Friendly name"
        case .keepAlive: "Keep alive"
        case .configChange: "Config change"
        case .uniqueRandomID: "Unique random ID"
        case .targetSoftware: "Target software"
        case .wirelessSignalStrength: "Wireless signal strength"
        case .dfuControlLegacy, .dfuControlUnsigned, .dfuControlSigned, .dfuControl: "Firmware update control"
        case .dfu: "Firmware update"
        case .batteryStatus: "Battery status"
        case .batteryVoltage: "Battery voltage"
        case .unifiedBattery: "Battery (unified)"
        case .chargingControl: "Charging control"
        case .ledControl: "LED control"
        case .forcePairing: "Force pairing"
        case .changeHost: "Change host"
        case .hostsInfo: "Hosts info"
        case .backlight2: "Backlight"
        case .reprogControlsV4: "Reprogrammable buttons"
        case .reportHIDUsage: "Report HID usage"
        case .persistentRemappableAction: "Persistent remappable action"
        case .wirelessDeviceStatus: "Wireless device status"
        case .remainingPairing: "Remaining pairings"
        case .firmwareProperties: "Firmware properties"
        case .adcMeasurement: "ADC measurement"
        case .leftRightSwap: "Left/right swap"
        case .swapButtonCancel: "Swap button cancel"
        case .pointerAxisOrientation: "Pointer axis orientation"
        case .verticalScrolling: "Vertical scrolling"
        case .smartShift: "SmartShift wheel"
        case .smartShiftEnhanced: "SmartShift wheel (enhanced)"
        case .hiResScrolling: "Hi-res scrolling"
        case .hiResWheel: "Hi-res wheel"
        case .lowResWheel: "Low-res wheel"
        case .thumbWheel: "Thumb wheel"
        case .mousePointer: "Mouse pointer"
        case .adjustableDPI: "Adjustable DPI"
        case .extendedAdjustableDPI: "Extended adjustable DPI"
        case .pointerSpeed: "Pointer speed"
        case .angleSnapping: "Angle snapping"
        case .surfaceTuning: "Surface tuning"
        case .xyStats: "XY stats"
        case .wheelStats: "Wheel stats"
        case .hybridTracking: "Hybrid tracking"
        case .gestures2: "Gestures"
        case .gKeys: "G-keys"
        case .mKeys: "M-keys"
        case .mr: "MR key"
        case .brightnessControl: "Brightness"
        case .reportRate: "Report rate"
        case .extendedReportRate: "Extended report rate"
        case .colorLEDEffects: "LED effects"
        case .rgbEffects: "RGB effects"
        case .perKeyLighting: "Per-key lighting"
        case .onboardProfiles: "Onboard profiles"
        case .mouseButtonSpy: "Mouse button spy"
        case .latencyMonitoring: "Latency monitoring"
        case .gamingAttachments: "Gaming attachments"
        case .forceFeedback: "Force feedback"
        case .sidetone: "Sidetone"
        case .equalizer: "Equalizer"
        case .headsetOut: "Headset out"
        }
    }

    public static func describe(_ id: UInt16) -> String {
        HIDPPFeature(rawValue: id)?.name ?? "Unknown"
    }
}

/// One row of a device's feature table.
public struct HIDPPFeatureEntry: Hashable, Sendable {
    public let index: UInt8
    public let id: UInt16
    public let type: UInt8
    public let version: UInt8
    public var name: String { HIDPPFeature.describe(id) }
    /// Type bit 7 = obsolete, bit 6 = hidden, bit 5 = engineering-only.
    public var isHidden: Bool { type & 0x60 != 0 }
}
