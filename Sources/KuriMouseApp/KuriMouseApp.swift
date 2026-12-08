import AppKit
import ServiceManagement
import SwiftUI

/// App-wide state. Lives for the whole run, window open or not, so settings keep working
/// from the menu bar after the window is closed.
@MainActor
final class AppState {
    static let shared = AppState()
    let model = MouseModel()
    let tester = SmoothnessTester()
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task { await model.refresh() }
        // Re-read the mouse after sleep: wireless mice and macOS both reset state on wake.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3)) // let USB/the receiver come back first
                await AppState.shared.model.reconnect()
            }
        }
        model.watchForReconnects()
    }
}

@main
struct KuriMouseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppState.shared.model
    @State private var tester = AppState.shared.tester

    var body: some Scene {
        Window("KuriMouse", id: "main") {
            ContentView(model: model, tester: tester)
                .frame(minWidth: 640, idealWidth: 720, minHeight: 640, idealHeight: 860)
                .onAppear { AppDelegate.showInDock(true) }
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            Image(systemName: "computermouse.fill")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// True when macOS started KuriMouse because of "Start at Login": stay in the menu bar.
    static let launchedAtLogin: Bool = {
        if ProcessInfo.processInfo.arguments.contains("--background") { return true }
        // A login-item launch carries this Apple Event property.
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }()

    func applicationWillFinishLaunching(_ notification: Notification) {
        _ = Self.launchedAtLogin // read the launch event before it goes away
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppState.shared.start()
        if Self.launchedAtLogin {
            // Started at login: stay in the menu bar, no window, no Dock icon.
            DispatchQueue.main.async {
                NSApp.windows.filter { Self.isMainWindow($0) }.forEach { $0.close() }
                Self.showInDock(false)
            }
        } else {
            Self.showInDock(true)
            NSApp.activate()
        }
        // When the main window closes, keep running from the menu bar and leave the Dock.
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            // Checked after the close finishes: if no main window is left, go menu-bar only.
            Task { @MainActor in
                if !NSApp.windows.contains(where: { Self.isMainWindow($0) && $0.isVisible }) { Self.showInDock(false) }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Clicking the Dock icon (when shown) reopens the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }

    static func isMainWindow(_ w: NSWindow) -> Bool {
        w.identifier?.rawValue.hasPrefix("main") == true
    }

    static func showInDock(_ show: Bool) {
        let policy: NSApplication.ActivationPolicy = show ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
}

/// Start at Login, through macOS's own login-items service (System Settings → General → Login Items).
@MainActor
@Observable
final class LoginItem {
    var isEnabled: Bool = SMAppService.mainApp.status == .enabled
    var needsApproval: Bool = SMAppService.mainApp.status == .requiresApproval
    var error: String?

    func set(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
        if needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        needsApproval = status == .requiresApproval
    }
}
