import Foundation
import IOKit
import IOKit.hid

/// Records the arrival time of every raw report from a mouse interface, straight from the USB
/// receiver, before macOS turns them into cursor movement. This is the true hardware report rate.
///
/// Listen-only: it never changes, blocks or injects input. macOS requires the
/// Input Monitoring permission for it (`requestAccess()` shows the system prompt).
public final class RawMouseMonitor: @unchecked Sendable {
    private var device: IOHIDDevice?
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
    private let lock = NSLock()
    private var stamps: [Double] = []
    private var timebase = mach_timebase_info_data_t()

    public init() {
        mach_timebase_info(&timebase)
    }

    deinit {
        stop()
        buffer.deallocate()
    }

    public static var hasAccess: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Shows the macOS Input Monitoring prompt the first time; returns current state.
    @discardableResult
    public static func requestAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// The mouse interface sitting next to a given HID++ interface (same receiver / location).
    public static func mouseInterface(near hidpp: HIDDeviceInfo) -> HIDDeviceInfo? {
        HIDRegistry.allDevices().first { $0.isMouse && $0.locationID == hidpp.locationID && $0.productID == hidpp.productID }
    }

    /// Start recording. Must be called on the main thread (reports arrive on the main run loop).
    public func start(interface: HIDDeviceInfo) throws {
        stop()
        let service = HIDRegistry.service(registryID: interface.registryID)
        guard service != 0, let dev = IOHIDDeviceCreate(kCFAllocatorDefault, service) else {
            if service != 0 { IOObjectRelease(service) }
            throw HIDPPError.openFailed(Int32(bitPattern: 0xE00002C0))
        }
        IOObjectRelease(service)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportWithTimeStampCallback(dev, buffer, 256, rawReportCallback, ctx)
        IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else {
            IOHIDDeviceUnscheduleFromRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            throw HIDPPError.openFailed(r)
        }
        lock.lock(); stamps.removeAll(keepingCapacity: true); lock.unlock()
        device = dev
    }

    /// Stop and return the timestamps (seconds) recorded since `start`.
    @discardableResult
    public func stop() -> [Double] {
        if let dev = device {
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDDeviceUnscheduleFromRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            device = nil
        }
        lock.lock(); defer { lock.unlock() }
        return stamps
    }

    fileprivate func record(_ machTime: UInt64) {
        let ns = Double(machTime) * Double(timebase.numer) / Double(timebase.denom)
        lock.lock(); stamps.append(ns / 1e9); lock.unlock()
    }
}

private func rawReportCallback(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType, reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: CFIndex, timeStamp: UInt64
) {
    guard let context else { return }
    Unmanaged<RawMouseMonitor>.fromOpaque(context).takeUnretainedValue().record(timeStamp)
}
