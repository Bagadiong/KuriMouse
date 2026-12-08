import Foundation
import IOKit
import IOKit.hid

/// A snapshot of one HID interface as macOS sees it. Plain data, safe to pass between threads.
/// Read straight from the IORegistry, so listing devices needs no permission.
public struct HIDDeviceInfo: Identifiable, Hashable, Sendable {
    public var id: UInt64 { registryID }
    public let registryID: UInt64
    public let vendorID: Int
    public let productID: Int
    public let product: String
    public let manufacturer: String
    public let transport: String
    public let primaryUsagePage: Int
    public let primaryUsage: Int
    public let locationID: Int
    public let serialNumber: String
    public let reportIDs: Set<UInt8>
    public let maxInputReportSize: Int
    public let maxOutputReportSize: Int

    public var isLogitech: Bool { vendorID == 0x046D }
    /// Logitech's vendor-defined page; the HID++ control channel lives here.
    public var isHIDPPInterface: Bool {
        isLogitech && primaryUsagePage == 0xFF00 && (reportIDs.contains(0x10) || reportIDs.contains(0x11))
    }
    public var isMouse: Bool { primaryUsagePage == 0x01 && primaryUsage == 0x02 }

    public var supportsShortHIDPP: Bool { reportIDs.contains(0x10) }
    public var supportsLongHIDPP: Bool { reportIDs.contains(0x11) }

    public var usbID: String { String(format: "%04x:%04x", vendorID, productID) }
}

public enum HIDRegistry {
    /// All HID interfaces currently known to macOS.
    public static func allDevices() -> [HIDDeviceInfo] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOHIDDeviceKey), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var result: [HIDDeviceInfo] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let info = info(for: service) { result.append(info) }
        }
        return result
    }

    static func info(for service: io_service_t) -> HIDDeviceInfo? {
        var regID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &regID)
        func prop(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        func int(_ key: String) -> Int { (prop(key) as? NSNumber)?.intValue ?? 0 }
        func str(_ key: String) -> String { (prop(key) as? String) ?? "" }

        let descriptor = (prop(kIOHIDReportDescriptorKey) as? Data).map { [UInt8]($0) } ?? []
        return HIDDeviceInfo(
            registryID: regID,
            vendorID: int(kIOHIDVendorIDKey),
            productID: int(kIOHIDProductIDKey),
            product: str(kIOHIDProductKey),
            manufacturer: str(kIOHIDManufacturerKey),
            transport: str(kIOHIDTransportKey),
            primaryUsagePage: int(kIOHIDPrimaryUsagePageKey),
            primaryUsage: int(kIOHIDPrimaryUsageKey),
            locationID: int(kIOHIDLocationIDKey),
            serialNumber: str(kIOHIDSerialNumberKey),
            reportIDs: ReportDescriptor.reportIDs(in: descriptor),
            maxInputReportSize: int(kIOHIDMaxInputReportSizeKey),
            maxOutputReportSize: int(kIOHIDMaxOutputReportSizeKey)
        )
    }

    /// Re-find the live service for a snapshot (for opening it).
    static func service(registryID: UInt64) -> io_service_t {
        IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(registryID))
    }
}

/// Minimal HID report-descriptor parser: only what we need (which report IDs exist).
public enum ReportDescriptor {
    public static func reportIDs(in d: [UInt8]) -> Set<UInt8> {
        var ids = Set<UInt8>()
        var i = 0
        while i < d.count {
            let prefix = d[i]
            if prefix == 0xFE { // long item: 0xFE, size, tag, data...
                guard i + 1 < d.count else { break }
                i += 3 + Int(d[i + 1])
                continue
            }
            let sizeCode = Int(prefix & 0x03)
            let size = sizeCode == 3 ? 4 : sizeCode
            if prefix & 0xFC == 0x84, size >= 1, i + 1 < d.count { // Global item: Report ID
                ids.insert(d[i + 1])
            }
            i += 1 + size
        }
        return ids
    }
}
