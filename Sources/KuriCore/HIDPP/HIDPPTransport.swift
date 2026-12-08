import Foundation
import IOKit
import IOKit.hid

/// Sends HID++ requests to one Logitech HID interface and waits for the matching reply.
///
/// IOKit delivers input reports on a run loop, so the transport owns a private thread
/// running one. `request` blocks the *calling* thread (never call it on the main thread)
/// until the reply arrives or the timeout passes.
public final class HIDPPTransport: @unchecked Sendable {
    public let info: HIDDeviceInfo
    /// Software ID put in every request so we can tell our replies from device notifications.
    static let softwareID: UInt8 = 0x0B

    private var device: IOHIDDevice?
    private var runLoop: CFRunLoop?
    private var thread: Thread?
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 128)

    private let stateLock = NSLock()
    private var pendingRequest: HIDPPMessage?
    private var pendingReply: HIDPPMessage?
    private var pendingSignal: DispatchSemaphore?
    private let requestLock = NSLock() // one request in flight at a time

    /// Called (on the transport thread) for every HID++ report that is not a reply to us.
    public var onNotification: (@Sendable (HIDPPMessage) -> Void)?

    public init(info: HIDDeviceInfo) {
        self.info = info
    }

    deinit {
        close()
        inputBuffer.deallocate()
    }

    public func open() throws {
        guard device == nil else { return }
        let service = HIDRegistry.service(registryID: info.registryID)
        guard service != 0 else { throw HIDPPError.openFailed(Int32(bitPattern: 0xE00002C0)) } // not found
        defer { IOObjectRelease(service) }
        guard let dev = IOHIDDeviceCreate(kCFAllocatorDefault, service) else {
            throw HIDPPError.openFailed(Int32(bitPattern: 0xE00002BC))
        }

        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var openResult: IOReturn = kIOReturnSuccess
        // IOKit handles aren't Sendable; they are only touched by the HID thread until `ready` fires.
        nonisolated(unsafe) let hidDevice = dev
        nonisolated(unsafe) let context = Unmanaged.passUnretained(self).toOpaque()
        nonisolated(unsafe) let buffer = inputBuffer
        let t = Thread { [weak self] in
            guard let self else { ready.signal(); return }
            let rl = CFRunLoopGetCurrent()!
            self.runLoop = rl
            IOHIDDeviceRegisterInputReportCallback(hidDevice, buffer, 128, hidppInputCallback, context)
            IOHIDDeviceScheduleWithRunLoop(hidDevice, rl, CFRunLoopMode.defaultMode.rawValue)
            openResult = IOHIDDeviceOpen(hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
            ready.signal()
            if openResult != kIOReturnSuccess { return }
            // Keep the run loop alive even if no source is pending.
            let keepAlive = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 0, 0, 0) { _ in }
            CFRunLoopAddTimer(rl, keepAlive, .defaultMode)
            CFRunLoopRun()
        }
        t.name = "KuriMouse.HIDPP.\(info.usbID)"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
        ready.wait()
        if openResult != kIOReturnSuccess {
            thread = nil
            throw HIDPPError.openFailed(openResult)
        }
        device = dev
    }

    public func close() {
        guard let dev = device else { return }
        IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        if let rl = runLoop {
            IOHIDDeviceUnscheduleFromRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
            CFRunLoopStop(rl)
        }
        device = nil
        runLoop = nil
        thread = nil
    }

    /// Pick the smallest report type that fits the parameters and that this interface supports.
    func reportID(forParameterCount n: Int) -> HIDPPReportID {
        if n <= 3, info.supportsShortHIDPP { return .short }
        if info.supportsLongHIDPP { return .long }
        return .short
    }

    /// Send a HID++ request and wait for its reply. Throws on timeout or device error.
    public func request(deviceIndex: UInt8, featureIndex: UInt8, function: UInt8, parameters: [UInt8] = [], timeout: TimeInterval = 2.0) throws -> HIDPPMessage {
        guard let dev = device else { throw HIDPPError.notOpen }
        requestLock.lock()
        defer { requestLock.unlock() }

        let msg = HIDPPMessage(
            reportID: reportID(forParameterCount: parameters.count),
            deviceIndex: deviceIndex,
            featureIndex: featureIndex,
            function: function,
            softwareID: Self.softwareID,
            parameters: parameters
        )
        let signal = DispatchSemaphore(value: 0)
        stateLock.lock()
        pendingRequest = msg
        pendingReply = nil
        pendingSignal = signal
        stateLock.unlock()

        let bytes = msg.encoded()
        let result = bytes.withUnsafeBufferPointer { buf in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(bytes[0]), buf.baseAddress!, buf.count)
        }
        if result != kIOReturnSuccess {
            clearPending()
            throw HIDPPError.sendFailed(result)
        }

        let waited = signal.wait(timeout: .now() + timeout)
        stateLock.lock()
        let reply = pendingReply
        stateLock.unlock()
        clearPending()

        guard waited == .success, let reply else { throw HIDPPError.timeout }
        if let code = reply.errorCode {
            throw HIDPPError.deviceError(code: code, hidpp20: reply.isHIDPP20Error)
        }
        return reply
    }

    private func clearPending() {
        stateLock.lock()
        pendingRequest = nil
        pendingReply = nil
        pendingSignal = nil
        stateLock.unlock()
    }

    fileprivate func handleInput(_ bytes: [UInt8]) {
        guard let msg = HIDPPMessage.decode(bytes) else { return }
        stateLock.lock()
        if let req = pendingRequest, pendingReply == nil, msg.answers(req) {
            pendingReply = msg
            let s = pendingSignal
            stateLock.unlock()
            s?.signal()
            return
        }
        stateLock.unlock()
        onNotification?(msg)
    }
}

private func hidppInputCallback(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType,
    reportID: UInt32,
    report: UnsafeMutablePointer<UInt8>,
    length: CFIndex
) {
    guard let context, length > 0 else { return }
    let transport = Unmanaged<HIDPPTransport>.fromOpaque(context).takeUnretainedValue()
    transport.handleInput(Array(UnsafeBufferPointer(start: report, count: length)))
}
