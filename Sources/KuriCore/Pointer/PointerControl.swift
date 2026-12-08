import Foundation
import IOKit
import IOKit.hidsystem

/// One of macOS's pointer-acceleration curves (the `HIDAccelCurves` table a mouse carries).
/// macOS picks the curve by the tracking-speed setting (`index`, 0…3) and maps hand speed to cursor speed.
public struct AccelCurve: Equatable, Sendable {
    public var index: Double
    public var gainLinear: Double
    public var gainParabolic: Double
    public var gainCubic: Double
    public var gainQuartic: Double
    public var tangentSpeedLinear: Double
    public var tangentSpeedParabolicRoot: Double

    public init(index: Double, gainLinear: Double, gainParabolic: Double = 0, gainCubic: Double = 0, gainQuartic: Double = 0,
                tangentSpeedLinear: Double = 0, tangentSpeedParabolicRoot: Double = 0) {
        self.index = index
        self.gainLinear = gainLinear
        self.gainParabolic = gainParabolic
        self.gainCubic = gainCubic
        self.gainQuartic = gainQuartic
        self.tangentSpeedLinear = tangentSpeedLinear
        self.tangentSpeedParabolicRoot = tangentSpeedParabolicRoot
    }

    /// Parse the registry dictionary (all values are 16.16 fixed point).
    public init?(registry d: [String: Any]) {
        func fx(_ k: String) -> Double { ((d[k] as? NSNumber)?.doubleValue ?? 0) / 65536 }
        guard d["HIDAccelIndex"] != nil else { return nil }
        self.init(index: fx("HIDAccelIndex"), gainLinear: fx("HIDAccelGainLinear"), gainParabolic: fx("HIDAccelGainParabolic"),
                  gainCubic: fx("HIDAccelGainCubic"), gainQuartic: fx("HIDAccelGainQuartic"),
                  tangentSpeedLinear: fx("HIDAccelTangentSpeedLinear"), tangentSpeedParabolicRoot: fx("HIDAccelTangentSpeedParabolicRoot"))
    }

    func polynomial(_ x: Double) -> Double {
        gainLinear * x + gainParabolic * x * x + gainCubic * x * x * x + gainQuartic * x * x * x * x
    }

    func slope(_ x: Double) -> Double {
        gainLinear + 2 * gainParabolic * x + 3 * gainCubic * x * x + 4 * gainQuartic * x * x * x
    }

    /// Cursor speed for a hand speed (same arbitrary units on both axes). A polynomial up to the
    /// linear tangent point, a straight continuation after it, and square-root growth past the
    /// root tangent point. This reproduces the curve's shape for display; it is not bit-exact.
    public func output(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        let t1 = tangentSpeedLinear > 0 ? tangentSpeedLinear : .infinity
        if x <= t1 { return polynomial(x) }
        let y1 = polynomial(t1), s1 = slope(t1)
        let t2 = tangentSpeedParabolicRoot > t1 ? tangentSpeedParabolicRoot : .infinity
        if x <= t2 { return y1 + s1 * (x - t1) }
        let y2 = y1 + s1 * (t2 - t1)
        return y2 + 2 * s1 * t2.squareRoot() * (x.squareRoot() - t2.squareRoot())
    }

    /// Curve for a tracking speed between table entries (linear blend of the two neighbours).
    public static func blended(_ curves: [AccelCurve], speed: Double) -> (Double) -> Double {
        let sorted = curves.sorted { $0.index < $1.index }
        guard let first = sorted.first else { return { $0 * max(speed, 0.05) } }
        guard let upper = sorted.firstIndex(where: { $0.index >= speed }) else { return sorted.last!.output }
        if upper == 0 { return first.output }
        let a = sorted[upper - 1], b = sorted[upper]
        let t = b.index > a.index ? (speed - a.index) / (b.index - a.index) : 0
        return { x in a.output(x) * (1 - t) + b.output(x) * t }
    }
}

/// Reads and sets pointer speed for one mouse through macOS's input system (IOHIDServiceClient),
/// the same per-device property System Settings drives. Nothing is injected; macOS does the moving.
public enum PointerControl {
    /// macOS tracking-speed scale (System Settings slider goes 0…3).
    public static let speedRange: ClosedRange<Double> = 0...3

    /// One long-lived connection: service handles are only valid while their client is alive.
    nonisolated(unsafe) private static let sharedClient = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private static let lock = NSLock()

    static func client() -> IOHIDEventSystemClient { sharedClient }

    nonisolated(unsafe) private static var cache: [String: [IOHIDServiceClient]] = [:]

    /// Pointer services of a mouse, matched by USB vendor/product ID (all of its pointing interfaces).
    /// Cached: enumerating every HID service asks macOS's input daemon (the same process that moves
    /// your cursor) for a full list, so it is only done when the mouse isn't already known.
    static func services(vendorID: Int, productID: Int) -> [IOHIDServiceClient] {
        lock.lock(); defer { lock.unlock() }
        let key = "\(vendorID):\(productID)"
        if let cached = cache[key], let first = cached.first,
           IOHIDServiceClientCopyProperty(first, kIOHIDVendorIDKey as CFString) != nil { // still connected
            return cached
        }
        let found = enumerate(vendorID: vendorID, productID: productID)
        cache[key] = found
        return found
    }

    private static func enumerate(vendorID: Int, productID: Int) -> [IOHIDServiceClient] {
        let all = (IOHIDEventSystemClientCopyServices(client()) as? [IOHIDServiceClient]) ?? []
        return all.filter { s in
            func int(_ k: String) -> Int? { (IOHIDServiceClientCopyProperty(s, k as CFString) as? NSNumber)?.intValue }
            return int(kIOHIDVendorIDKey) == vendorID && int(kIOHIDProductIDKey) == productID
                && int(kIOHIDPrimaryUsagePageKey) == 1 && int(kIOHIDPrimaryUsageKey) == 2
        }
    }

    /// macOS's "raw" value: acceleration and scaling off, mouse counts go straight to the cursor.
    public static let rawValue = -1.0

    public static func isRaw(_ v: Double) -> Bool { v < 0 }

    /// Current tracking speed of this mouse (0…3, or -1 for raw), or nil if the mouse isn't connected.
    public static func speed(vendorID: Int, productID: Int) -> Double? {
        guard let s = services(vendorID: vendorID, productID: productID).first,
              let v = IOHIDServiceClientCopyProperty(s, "HIDMouseAcceleration" as CFString) as? NSNumber else { return nil }
        return v.doubleValue / 65536
    }

    /// Set tracking speed for this mouse only (0…3, or `rawValue` for raw). Returns false if macOS
    /// refused or the mouse is absent.
    @discardableResult
    public static func setSpeed(_ speed: Double, vendorID: Int, productID: Int) -> Bool {
        let clamped = isRaw(speed) ? rawValue : min(max(speed, speedRange.lowerBound), speedRange.upperBound)
        let value = Int((clamped * 65536).rounded())
        let targets = services(vendorID: vendorID, productID: productID)
        guard !targets.isEmpty else { return false }
        return targets.allSatisfy { IOHIDServiceClientSetProperty($0, "HIDMouseAcceleration" as CFString, value as CFNumber) }
    }

    /// The value macOS applies to mice KuriMouse doesn't override: 0…3, or -1 (raw) when
    /// pointer acceleration is switched off in System Settings.
    public static func systemSpeed() -> Double {
        if let v = IOHIDEventSystemClientCopyProperty(client(), "HIDMouseAcceleration" as CFString) as? NSNumber {
            return v.doubleValue / 65536
        }
        let pref = CFPreferencesCopyValue("com.apple.mouse.scaling" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (pref as? NSNumber)?.doubleValue ?? 1
    }

    /// Pointer acceleration is a system-wide macOS switch (System Settings → Mouse → Advanced).
    /// macOS only lets System Settings change it, so KuriMouse reads it and links there.
    public static var accelerationEnabled: Bool {
        let linear = CFPreferencesCopyValue("com.apple.mouse.linear" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return !((linear as? NSNumber)?.boolValue ?? false)
    }

    /// The acceleration curves macOS uses for a mouse. Many mice don't carry their own table, in
    /// which case macOS's standard mouse table (shared by its generic HID drivers) applies.
    public static func accelerationCurves(hidRegistryID: UInt64) -> [AccelCurve] {
        let own = curves(below: HIDRegistry.service(registryID: hidRegistryID))
        if !own.isEmpty { return own }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iterator) == KERN_SUCCESS else { return defaultCurves }
        defer { IOObjectRelease(iterator) }
        while case let s = IOIteratorNext(iterator), s != 0 {
            defer { IOObjectRelease(s) }
            if IOObjectConformsTo(s, "AppleMultitouchTrackpadHIDEventDriver") != 0 { continue } // trackpad curves differ
            IOObjectRetain(s)
            let found = curves(below: s)
            if !found.isEmpty { return found }
        }
        return defaultCurves
    }

    /// Curve table on `entry` or anything below it. Consumes `entry`.
    static func curves(below entry: io_registry_entry_t) -> [AccelCurve] {
        guard entry != 0 else { return [] }
        defer { IOObjectRelease(entry) }
        if let own = curveTable(of: entry) { return own }
        // The curves live on the event driver below the HID device, either as a property or
        // nested in "HIDEventServiceProperties" / "IOMatchedPersonality".
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(entry, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            if let found = curveTable(of: child) { return found }
        }
        return []
    }

    static func curveTable(of e: io_registry_entry_t) -> [AccelCurve]? {
        func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        let candidates: [Any?] = [
            prop("HIDAccelCurves"),
            (prop("HIDEventServiceProperties") as? [String: Any])?["HIDAccelCurves"],
            (prop("IOMatchedPersonality") as? [String: Any])?["HIDAccelCurves"],
        ]
        for c in candidates {
            let curves = ((c as? [[String: Any]]) ?? []).compactMap(AccelCurve.init(registry:))
            if !curves.isEmpty { return curves }
        }
        return nil
    }

    /// Fallback table (values read from a Logitech receiver on macOS 27) for when none is found.
    public static let defaultCurves: [AccelCurve] = [
        AccelCurve(index: 0, gainLinear: 1, tangentSpeedLinear: 8),
        AccelCurve(index: 0.125, gainLinear: 0.92, gainParabolic: 0.4, gainCubic: 0.08, tangentSpeedLinear: 8.2, tangentSpeedParabolicRoot: 19),
        AccelCurve(index: 0.5, gainLinear: 0.95, gainParabolic: 1.45, tangentSpeedLinear: 7, tangentSpeedParabolicRoot: 15),
        AccelCurve(index: 1, gainLinear: 1, gainParabolic: 1.66, tangentSpeedLinear: 7, tangentSpeedParabolicRoot: 16),
        AccelCurve(index: 2, gainLinear: 1, gainParabolic: 1.88, tangentSpeedLinear: 7, tangentSpeedParabolicRoot: 18),
        AccelCurve(index: 3, gainLinear: 1, gainParabolic: 2.1, tangentSpeedLinear: 7, tangentSpeedParabolicRoot: 19),
    ]
}
