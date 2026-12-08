import Foundation

/// Turns wheel notches into a gliding, trackpad-style scroll: each notch adds distance, and the
/// distance is released over the following frames with an exponential ease-out (fast start,
/// gentle stop), like momentum on a Magic Mouse. Pure maths, so it is unit-tested.
public struct SmoothScrollModel: Sendable {
    /// Time constant of the glide, seconds. Larger = longer, floatier glide.
    public var tau: Double
    public private(set) var remainingX = 0.0
    public private(set) var remainingY = 0.0
    private var lastNotch: TimeInterval = -1
    private var streak = 0

    /// Base distance of one wheel notch, in pixels.
    public static let pixelsPerNotch = 48.0

    public init(tau: Double) { self.tau = tau }

    /// Map the 0…1 "smoothness" setting to a glide time constant (60 ms … 300 ms).
    public static func tau(forSmoothness s: Double) -> Double { 0.06 + 0.24 * min(max(s, 0), 1) }

    public var isActive: Bool { abs(remainingX) >= 0.5 || abs(remainingY) >= 0.5 }

    /// Add wheel notches (signed). Quick successive notches scroll further (up to 3×), like a flick.
    public mutating func addNotches(x: Double, y: Double, speed: Double, at time: TimeInterval) {
        if lastNotch >= 0, time - lastNotch < 0.07 { streak = min(streak + 1, 8) } else { streak = 0 }
        lastNotch = time
        let boost = 1 + Double(streak) * 0.25
        let step = Self.pixelsPerNotch * speed * boost
        // Reversing direction cancels the remaining glide ("catch" the page).
        if y != 0, remainingY != 0, (y > 0) != (remainingY > 0) { remainingY = 0 }
        if x != 0, remainingX != 0, (x > 0) != (remainingX > 0) { remainingX = 0 }
        remainingY += y * step
        remainingX += x * step
    }

    /// Advance by `dt` seconds; returns the pixels to scroll this frame.
    public mutating func advance(dt: Double) -> (x: Double, y: Double) {
        let portion = 1 - exp(-dt / max(tau, 0.001))
        var outX = remainingX * portion
        var outY = remainingY * portion
        // Finish the tail in one go instead of creeping by sub-pixels forever.
        if abs(remainingX - outX) < 0.5 { outX = remainingX }
        if abs(remainingY - outY) < 0.5 { outY = remainingY }
        remainingX -= outX
        remainingY -= outY
        return (outX, outY)
    }

    public mutating func stop() {
        remainingX = 0
        remainingY = 0
        streak = 0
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

/// One scroll event to post: its gesture phase, momentum phase, and whether it carries movement.
/// Phase values match CGEvent fields: scroll phase 1 began, 2 changed, 4 ended;
/// momentum phase 1 begin, 2 continue, 3 end.
public struct ScrollPhaseStep: Equatable, Sendable {
    public var scrollPhase: Int64
    public var momentumPhase: Int64
    public var carriesDelta: Bool
}

/// Orders smooth-scroll events the way a trackpad does: a short "touch" while wheel notches
/// arrive, then the glide as momentum. macOS only lets content stretch past a page's edge while
/// a finger is "down"; during momentum it gives a small bounce and stops at the edge.
public struct ScrollPhaseSequencer: Sendable {
    public enum State: Sendable { case idle, touching, momentum }
    public private(set) var state: State = .idle

    public init() {}

    static let began = ScrollPhaseStep(scrollPhase: 1, momentumPhase: 0, carriesDelta: true)
    static let changed = ScrollPhaseStep(scrollPhase: 2, momentumPhase: 0, carriesDelta: true)
    static let ended = ScrollPhaseStep(scrollPhase: 4, momentumPhase: 0, carriesDelta: false)
    static let momentumBegin = ScrollPhaseStep(scrollPhase: 0, momentumPhase: 1, carriesDelta: true)
    static let momentumContinue = ScrollPhaseStep(scrollPhase: 0, momentumPhase: 2, carriesDelta: true)
    static let momentumEnd = ScrollPhaseStep(scrollPhase: 0, momentumPhase: 3, carriesDelta: false)

    /// Events for one frame. `newInput`: wheel notches arrived since the last frame.
    /// `finished`: the glide has no distance left after this frame.
    public mutating func frame(newInput: Bool, finished: Bool) -> [ScrollPhaseStep] {
        var out: [ScrollPhaseStep] = []
        if newInput {
            switch state {
            case .momentum: out = [Self.momentumEnd, Self.began] // a new notch "catches" the glide
            case .idle: out = [Self.began]
            case .touching: out = [Self.changed]
            }
            state = .touching
            if finished { out.append(Self.ended); state = .idle }
            return out
        }
        switch state {
        case .touching:
            out = [Self.ended, Self.momentumBegin]
            state = .momentum
        case .momentum:
            out = [Self.momentumContinue]
        case .idle:
            return []
        }
        if finished { out.append(Self.momentumEnd); state = .idle }
        return out
    }

    /// Close any open phase (used when stopping abruptly).
    public mutating func finish() -> [ScrollPhaseStep] {
        defer { state = .idle }
        switch state {
        case .touching: return [Self.ended]
        case .momentum: return [Self.momentumEnd]
        case .idle: return []
        }
    }
}
