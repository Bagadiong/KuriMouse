import Foundation

/// Turns wheel notches into a gliding, trackpad-style scroll: each notch adds the distance macOS
/// itself would scroll for it (including macOS's own scroll acceleration), and that distance is
/// released over the following frames with an exponential ease-out (fast start, gentle stop),
/// like momentum on a Magic Mouse. Pure maths, so it is unit-tested.
public struct SmoothScrollModel: Sendable {
    /// Time constant of the glide, seconds. Larger = longer, floatier glide.
    public var tau: Double
    public private(set) var remainingX = 0.0
    public private(set) var remainingY = 0.0
    /// Below this many pixels left, the glide finishes in one step.
    public static let tailPixels = 1.5

    public init(tau: Double) { self.tau = tau }

    /// Map the 0…1 "smoothness" setting to a glide time constant (60 ms … 300 ms).
    public static func tau(forSmoothness s: Double) -> Double { 0.06 + 0.24 * min(max(s, 0), 1) }

    public var isActive: Bool { abs(remainingX) >= 0.5 || abs(remainingY) >= 0.5 }

    /// The glide distance for one wheel notch: macOS's own pixel distance for it (already
    /// accelerated by macOS), scaled by the KuriMouse speed setting. A notch always moves at
    /// least one pixel, as it does without smooth scrolling.
    public static func distance(macOSPixels: Double, speed: Double) -> Double {
        guard macOSPixels != 0 else { return 0 }
        let d = abs(macOSPixels) * max(speed, 0)
        return (macOSPixels > 0 ? 1 : -1) * max(d, 1)
    }

    /// Add one notch's distance (signed pixels, see `distance`).
    public mutating func add(x: Double, y: Double) {
        // Reversing direction cancels the remaining glide ("catch" the page).
        if y != 0, remainingY != 0, (y > 0) != (remainingY > 0) { remainingY = 0 }
        if x != 0, remainingX != 0, (x > 0) != (remainingX > 0) { remainingX = 0 }
        remainingY += y
        remainingX += x
    }

    /// Advance by `dt` seconds; returns the pixels to scroll this frame.
    public mutating func advance(dt: Double) -> (x: Double, y: Double) {
        let portion = 1 - exp(-dt / max(tau, 0.001))
        var outX = remainingX * portion
        var outY = remainingY * portion
        // Finish the tail in one go: the last pixel or so would creep for ~180 ms without visibly
        // moving, and apps (Chrome's snapping feeds) can only settle once the glide has ended.
        if abs(remainingX - outX) < Self.tailPixels { outX = remainingX }
        if abs(remainingY - outY) < Self.tailPixels { outY = remainingY }
        remainingX -= outX
        remainingY -= outY
        return (outX, outY)
    }

    public mutating func stop() {
        remainingX = 0
        remainingY = 0
    }
}

/// Direction of a "hold a button and move" gesture.
public enum GestureDirection: String, Sendable, Equatable {
    case left, right, up, down
}

/// Recognises one gesture per button press once the mouse has moved far enough in one direction.
public struct GestureTracker: Sendable {
    public static let threshold = 60.0
    private var dx = 0.0
    private var dy = 0.0
    public private(set) var fired = false

    public init() {}

    /// Feed pointer movement (screen points, y grows downward). Returns a direction once.
    public mutating func add(dx: Double, dy: Double) -> GestureDirection? {
        guard !fired else { return nil }
        self.dx += dx
        self.dy += dy
        let ax = abs(self.dx), ay = abs(self.dy)
        guard max(ax, ay) >= Self.threshold else { return nil }
        fired = true
        if ax >= ay { return self.dx > 0 ? .right : .left }
        return self.dy > 0 ? .down : .up
    }
}
