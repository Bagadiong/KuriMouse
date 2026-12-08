import Foundation

/// A Logitech device that answered a HID++ 2.0 ping.
public struct LogitechConnection: Sendable {
    public let device: HIDPPDevice
    public let interface: HIDDeviceInfo
    public let protocolMajor: UInt8
    public let protocolMinor: UInt8
    /// True when the device sits behind a USB receiver (LIGHTSPEED / Bolt / Unifying).
    public var viaReceiver: Bool { device.deviceIndex != 0xFF }
}

public enum LogitechDiscovery {
    /// Known Logitech receiver product IDs (Unifying, Nano, LIGHTSPEED, Bolt).
    static let receiverPIDs: Set<Int> = [
        0xC517, 0xC518, 0xC51A, 0xC51B, 0xC521, 0xC525, 0xC526, 0xC52B, 0xC52E, 0xC52F,
        0xC531, 0xC532, 0xC534, 0xC537, 0xC539, 0xC53A, 0xC53D, 0xC53F, 0xC541, 0xC545,
        0xC547, 0xC548, 0xC54D,
    ]

    public static func isReceiver(_ info: HIDDeviceInfo) -> Bool {
        receiverPIDs.contains(info.productID) || info.product.localizedCaseInsensitiveContains("receiver")
    }

    /// The HID++ control interfaces of every connected Logitech device.
    public static func hidppInterfaces() -> [HIDDeviceInfo] {
        var seen = Set<UInt64>()
        return HIDRegistry.allDevices()
            .filter(\.isHIDPPInterface)
            .filter { seen.insert($0.registryID).inserted }
            .sorted { $0.locationID < $1.locationID }
    }

    /// Open each HID++ interface and find devices that answer. For receivers, slots 1–6 are
    /// tried; for directly connected devices, index 0xFF. Blocks for up to a few seconds.
    public static func discover(log: ((String) -> Void)? = nil) -> [LogitechConnection] {
        var found: [LogitechConnection] = []
        for iface in hidppInterfaces() {
            let transport = HIDPPTransport(info: iface)
            do {
                try transport.open()
            } catch {
                log?("\(iface.product) [\(iface.usbID)]: \(error)")
                continue
            }
            let indices: [UInt8] = isReceiver(iface) ? [1, 2, 3, 4, 5, 6] : [0xFF]
            var any = false
            for index in indices {
                let dev = HIDPPDevice(transport: transport, deviceIndex: index)
                do {
                    let v: (major: UInt8, minor: UInt8)
                    do {
                        v = try dev.protocolVersion(timeout: 0.6)
                    } catch HIDPPError.timeout {
                        // A paired slot that times out (instead of "unknown device") is usually a
                        // wireless mouse in power-saving sleep. The first request wakes it; ask again.
                        v = try dev.protocolVersion(timeout: 3.0)
                    }
                    // Receivers themselves speak HID++ 1.0 and answer index 0xFF with an error; skip < 2.0.
                    guard v.major >= 2 else { continue }
                    found.append(LogitechConnection(device: dev, interface: iface, protocolMajor: v.major, protocolMinor: v.minor))
                    any = true
                } catch {
                    log?("\(iface.product) [\(iface.usbID)] slot \(index == 0xFF ? "direct" : String(index)): \(error)")
                }
            }
            if !any { transport.close() }
        }
        return found
    }
}
