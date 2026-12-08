import AppKit
import KuriCore
import Observation
import SwiftUI

/// Runs a 5-second smoothness test two ways at once:
///  • "What apps receive": every mouse-move event delivered to this window, with AppKit's
///    event coalescing turned off (no permission needed). Close to what a game sees.
///  • "What the mouse sends": raw reports from the USB receiver (needs Input Monitoring).
@MainActor
@Observable
final class SmoothnessTester {
    enum State: Equatable { case idle, running(remaining: Int), done }

    var state: State = .idle
    var appReport: SmoothnessReport?
    var rawReport: SmoothnessReport?
    var rawNote: String?
    var hasInputMonitoring = RawMouseMonitor.hasAccess

    static let duration = 5
    private var appStamps: [Double] = []
    private let raw = RawMouseMonitor()
    private var rawRunning = false
    private var countdown: Task<Void, Never>?

    var isRunning: Bool { if case .running = state { true } else { false } }

    func recordAppEvent(_ timestamp: TimeInterval) {
        guard isRunning else { return }
        appStamps.append(timestamp)
    }

    func requestInputMonitoring() {
        RawMouseMonitor.requestAccess()
        hasInputMonitoring = RawMouseMonitor.hasAccess
        if !hasInputMonitoring, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func start(hidppInterface: HIDDeviceInfo?) {
        appStamps.removeAll(keepingCapacity: true)
        appReport = nil
        rawReport = nil
        rawNote = nil
        NSEvent.isMouseCoalescingEnabled = false

        hasInputMonitoring = RawMouseMonitor.hasAccess
        rawRunning = false
        if hasInputMonitoring, let hidpp = hidppInterface, let mouse = RawMouseMonitor.mouseInterface(near: hidpp) {
            do {
                try raw.start(interface: mouse)
                rawRunning = true
            } catch {
                rawNote = "Raw measurement unavailable: \(error)"
            }
        } else if !hasInputMonitoring {
            rawNote = "Allow Input Monitoring to also measure what the mouse itself sends."
        }

        state = .running(remaining: Self.duration)
        countdown?.cancel()
        countdown = Task { [weak self] in
            for remaining in stride(from: Self.duration - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if remaining == 0 { self.finish() } else { self.state = .running(remaining: remaining) }
            }
        }
    }

    private func finish() {
        NSEvent.isMouseCoalescingEnabled = true
        let hz = Self.currentDisplayHz()
        appReport = SmoothnessAnalyzer.analyze(timestamps: appStamps, displayHz: hz)
        if rawRunning {
            rawReport = SmoothnessAnalyzer.analyze(timestamps: raw.stop(), displayHz: hz)
            rawRunning = false
        }
        state = .done
    }

    static func currentDisplayHz() -> Double {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        if let n = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let mode = CGDisplayCopyDisplayMode(n.uint32Value), mode.refreshRate > 0 {
            return mode.refreshRate
        }
        return Double(screen?.maximumFramesPerSecond ?? 60)
    }
}

/// The box the user moves the mouse inside during the test.
struct TrackingPad: NSViewRepresentable {
    let onMove: (TimeInterval) -> Void

    func makeNSView(context: Context) -> PadView {
        let v = PadView()
        v.onMove = onMove
        return v
    }

    func updateNSView(_ nsView: PadView, context: Context) {
        nsView.onMove = onMove
    }

    final class PadView: NSView {
        var onMove: ((TimeInterval) -> Void)?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        override func mouseMoved(with event: NSEvent) { onMove?(event.timestamp) }
        override func mouseDragged(with event: NSEvent) { onMove?(event.timestamp) }
    }
}
