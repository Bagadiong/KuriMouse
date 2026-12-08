import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// KuriMouse's input engine: a macOS event tap that adjusts mouse-wheel scrolling and mouse-button
/// actions. It runs on its own thread so the UI can never delay your mouse.
///
/// Anti-cheat rules built in:
///  • one physical press → at most one action; no macros, repeats or timing;
///  • it never moves the pointer or touches pointer motion;
///  • Game Mode: while a game is in front, every event passes through untouched.
public final class InputEngine: @unchecked Sendable {
    public enum Status: Equatable, Sendable {
        case off               // nothing to do (all settings are default)
        case needsPermission   // Accessibility permission not granted
        case active
        case pausedForGame(String)
    }

    /// Marks events KuriMouse posts itself so the tap lets them through.
    static let marker: Int64 = 0x4B55_5249 // "KURI"

    private let lock = NSLock()
    private var settings = InputSettings()
    private var scroll = ScrollTransform(reverse: false, speed: 1)
    private var gameName: String?
    private var swallowUp: Set<Int64> = []

    // Smooth scrolling: notches go into the model; a display-rate timer releases them.
    private var smooth = SmoothScrollModel(tau: 0.18)
    private var smoothTimer: DispatchSourceTimer?
    private let smoothQueue = DispatchQueue(label: "KuriMouse.SmoothScroll", qos: .userInteractive)
    private var smoothLast: TimeInterval = 0
    private var pixelRemainder = (x: 0.0, y: 0.0)

    // Gestures: which button is held and how far the mouse moved.
    private var gesture: (button: Int64, tracker: GestureTracker)?

    private var tap: CFMachPort?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var activationObserver: NSObjectProtocol?

    /// Called on the main thread whenever the status changes.
    public var onStatusChange: (@MainActor @Sendable (Status) -> Void)?
    public private(set) var status: Status = .off

    public init() {}

    public static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Shows the macOS Accessibility prompt (only the first time).
    public static func requestPermission() {
        // Value of kAXTrustedCheckOptionPrompt (a C global Swift 6 won't read directly).
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @MainActor
    public func update(_ new: InputSettings) {
        lock.lock()
        settings = new
        scroll = ScrollTransform(reverse: new.reverseMouseScroll, speed: new.scrollSpeed)
        smooth.tau = SmoothScrollModel.tau(forSmoothness: new.smoothness)
        if !new.smoothScrolling { smooth.stop() }
        lock.unlock()
        observeFrontApp()
        refreshGameState(NSWorkspace.shared.frontmostApplication)
        reconcile()
    }

    /// Start or stop the tap to match settings and permission.
    @MainActor
    public func reconcile() {
        lock.lock()
        let passthrough = settings.isPassthrough
        let game = settings.gameModeEnabled ? gameName : nil
        lock.unlock()

        if passthrough {
            stopTap()
            setStatus(.off)
            return
        }
        guard Self.hasPermission else {
            stopTap()
            setStatus(.needsPermission)
            return
        }
        if tap == nil { startTap() }
        setStatus(game.map { .pausedForGame($0) } ?? (tap != nil ? .active : .needsPermission))
    }

    @MainActor
    private func setStatus(_ s: Status) {
        guard s != status else { return }
        status = s
        onStatusChange?(s)
    }

    // MARK: Game Mode

    @MainActor
    private func observeFrontApp() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.refreshGameState(app)
                self?.reconcile()
            }
        }
    }

    @MainActor
    private func refreshGameState(_ app: NSRunningApplication?) {
        lock.lock()
        let isGame = app.map { settings.isGame(bundleID: $0.bundleIdentifier, name: $0.localizedName) } ?? false
        gameName = isGame ? (app?.localizedName ?? "a game") : nil
        swallowUp.removeAll()
        if isGame { smooth.stop() }
        let endGesture = isGame && gesture != nil
        if endGesture { gesture = nil }
        lock.unlock()
        if endGesture { CGAssociateMouseAndMouseCursorPosition(1) }
    }

    // MARK: Event tap

    private func startTap() {
        let mask: CGEventMask = (1 << CGEventType.scrollWheel.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.otherMouseUp.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: inputEngineCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        tap = port
        nonisolated(unsafe) let tapPort = port
        nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [weak self] in
            let rl = CFRunLoopGetCurrent()
            self?.runLoop = rl
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: tapPort, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        t.name = "KuriMouse.InputEngine"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
        ready.wait()
    }

    private func stopTap() {
        // Never leave the pointer frozen or a glide running when the engine stops.
        lock.lock()
        let hadGesture = gesture != nil
        gesture = nil
        let wasGliding = smoothTimer != nil
        smooth.stop()
        smoothTimer?.cancel()
        smoothTimer = nil
        pixelRemainder = (0, 0)
        lock.unlock()
        if wasGliding { Self.postGlideEnd() }
        if hadGesture { CGAssociateMouseAndMouseCursorPosition(1) }
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        if let rl = runLoop { CFRunLoopStop(rl) }
        tap = nil
        runLoop = nil
        thread = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> CGEvent? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return event
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return event }

        lock.lock()
        defer { lock.unlock() }
        if settings.gameModeEnabled, gameName != nil { return event }

        switch type {
        case .scrollWheel:
            // Continuous = trackpad / Magic Mouse; leave those alone.
            guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return event }
            if settings.smoothScrolling {
                // macOS has already worked out how far this notch scrolls, with its own
                // acceleration, in pixels. Glide exactly that far (times the speed setting).
                let sign = settings.reverseMouseScroll ? -1.0 : 1.0
                let y = Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)) * sign
                let x = Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)) * sign
                guard x != 0 || y != 0 else { return event }
                smooth.add(x: SmoothScrollModel.distance(macOSPixels: x, speed: settings.scrollSpeed),
                           y: SmoothScrollModel.distance(macOSPixels: y, speed: settings.scrollSpeed))
                startSmoothTimerLocked()
                return nil // replaced by the gliding stream
            }
            guard scroll.reverse || abs(scroll.speed - 1) > 0.001 else { return event }
            let lines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(scroll.lines(Int(lines))))
            for field in [CGEventField.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2] {
                event.setDoubleValueField(field, value: scroll.continuous(event.getDoubleValueField(field)))
            }
            for field in [CGEventField.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
                event.setIntegerValueField(field, value: Int64(scroll.continuous(Double(event.getIntegerValueField(field))).rounded()))
            }
            if scroll.reverse {
                event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
            }
            return event

        case .otherMouseDragged:
            guard var g = gesture else { return event }
            let dir = g.tracker.add(dx: event.getDoubleValueField(.mouseEventDeltaX), dy: event.getDoubleValueField(.mouseEventDeltaY))
            gesture = g
            if let dir { DispatchQueue.main.async { Self.performGesture(dir) } }
            return nil

        case .otherMouseDown where settings.gestureButton.map(Int64.init) == event.getIntegerValueField(.mouseEventButtonNumber):
            // Hold to gesture: freeze the pointer while the button is down (like a swipe).
            gesture = (event.getIntegerValueField(.mouseEventButtonNumber), GestureTracker())
            CGAssociateMouseAndMouseCursorPosition(0)
            return nil

        case .otherMouseUp where gesture?.button == event.getIntegerValueField(.mouseEventButtonNumber):
            let g = gesture!
            gesture = nil
            CGAssociateMouseAndMouseCursorPosition(1)
            if !g.tracker.fired {
                // No movement: behave like a normal click of that button.
                let action = settings.action(forButton: Int(g.button))
                let location = event.location
                DispatchQueue.main.async {
                    if action == .standard { Self.postClick(button: g.button, at: location) } else { Self.perform(action) }
                }
            }
            return nil

        case .otherMouseDown, .otherMouseUp:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            let action = settings.action(forButton: Int(button))
            let isDown = type == .otherMouseDown
            switch action {
            case .standard:
                return event
            case .middleClick:
                event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                return event
            default:
                if isDown {
                    swallowUp.insert(button)
                    let a = action
                    DispatchQueue.main.async { Self.perform(a) }
                    return nil
                }
                return swallowUp.remove(button) != nil ? nil : event
            }

        default:
            return event
        }
    }

    // MARK: Smooth scrolling

    /// Start the frame timer if it isn't running. Caller holds `lock`.
    private func startSmoothTimerLocked() {
        guard smoothTimer == nil else { return }
        let hz = max(60.0, Double(NSScreen.main?.maximumFramesPerSecond ?? 120))
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: smoothQueue)
        t.schedule(deadline: .now(), repeating: 1.0 / hz, leeway: .microseconds(500))
        smoothLast = ProcessInfo.processInfo.systemUptime
        t.setEventHandler { [weak self] in self?.smoothTick() }
        smoothTimer = t
        t.resume()
    }

    private func smoothTick() {
        lock.lock()
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(now - smoothLast, 0.05)
        smoothLast = now
        let (dx, dy) = smooth.advance(dt: dt)
        let done = !smooth.isActive
        if done {
            smoothTimer?.cancel()
            smoothTimer = nil
        }
        // Carry sub-pixel fractions so slow glides still move smoothly.
        pixelRemainder.x += dx
        pixelRemainder.y += dy
        let px = pixelRemainder.x.rounded(.towardZero), py = pixelRemainder.y.rounded(.towardZero)
        pixelRemainder.x -= px
        pixelRemainder.y -= py
        if done { pixelRemainder = (0, 0) }
        lock.unlock()

        if px != 0 || py != 0, let e = Self.makeScrollEvent(pixelX: Int32(px), pixelY: Int32(py)) {
            Self.post(e)
        }
        if done { Self.postGlideEnd() }
    }

    private static func post(_ e: CGEvent) {
        if let loc = CGEvent(source: nil)?.location { e.location = loc }
        e.post(tap: .cghidEventTap)
    }

    /// Tell apps the scroll is over. Without phases, Chrome only ends a scroll after 500 ms of
    /// silence, so snapping feeds (Reels, Shorts) waited before settling. An empty touch-and-release
    /// ends it at once; it carries no movement, so AppKit pages don't move or stretch.
    private static func postGlideEnd() {
        for e in glideEndEvents() { post(e) }
    }

    static func glideEndEvents() -> [CGEvent] {
        [Int64(1), 4].compactMap { phase -> CGEvent? in // began, ended
            guard let e = makeScrollEvent(pixelX: 0, pixelY: 0) else { return nil }
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            return e
        }
    }

    /// One frame of the glide as a continuous (pixel-precise) scroll event with no gesture or
    /// momentum phase. Apps scroll by exactly these pixels and stop cleanly at a page's edge.
    /// Phased events (finger down, then momentum) must not be used: AppKit ignores the distance
    /// in momentum events it didn't create, so pages crawled and then jumped.
    static func makeScrollEvent(pixelX: Int32, pixelY: Int32) -> CGEvent? {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: pixelY, wheel2: pixelX, wheel3: 0) else { return nil }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        // Whole pixels only, in both fields, so every app sees the same distance; fractions carry to the next frame.
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(pixelY))
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(pixelX))
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(pixelY))
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(pixelX))
        e.setIntegerValueField(.eventSourceUserData, value: marker)
        return e
    }

    // MARK: Gestures

    @MainActor
    static func performGesture(_ d: GestureDirection) {
        switch d {
        case .left: postShortcut(key: 123, flags: .maskControl)  // ⌃← previous desktop
        case .right: postShortcut(key: 124, flags: .maskControl) // ⌃→ next desktop
        case .up: openMissionControl(nil)
        case .down: openMissionControl("2") // App windows
        }
    }

    /// Re-send a click KuriMouse held back while waiting to see if it became a gesture.
    static func postClick(button: Int64, at location: CGPoint) {
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location,
                                  mouseButton: CGMouseButton(rawValue: UInt32(button)) ?? .center) else { continue }
            e.setIntegerValueField(.mouseEventButtonNumber, value: button)
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cghidEventTap)
        }
    }

    // MARK: Actions

    @MainActor
    static func perform(_ action: ButtonAction) {
        switch action {
        case .back: postShortcut(key: 33, flags: .maskCommand)    // ⌘[
        case .forward: postShortcut(key: 30, flags: .maskCommand) // ⌘]
        case .missionControl: openMissionControl(nil)
        case .appExpose: openMissionControl("2")
        case .showDesktop: openMissionControl("1")
        case .standard, .middleClick, .disabled: break
        }
    }

    static func postShortcut(key: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cghidEventTap)
        }
    }

    @MainActor
    static func openMissionControl(_ argument: String?) {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        if let argument { config.arguments = [argument] }
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }
}

private func inputEngineCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<InputEngine>.fromOpaque(refcon).takeUnretainedValue()
    return engine.handle(type: type, event: event).map { Unmanaged.passUnretained($0) }
}

