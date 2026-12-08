import KuriCore
import SwiftUI

enum Pane: String, CaseIterable, Identifiable, Hashable {
    case dashboard, performance, pointer, scrolling, buttons, profiles, gameMode, smoothness, setup, details

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .performance: "Performance"
        case .pointer: "Pointer"
        case .scrolling: "Scrolling"
        case .buttons: "Buttons & Gestures"
        case .profiles: "Profiles"
        case .gameMode: "Game Mode"
        case .smoothness: "Smoothness Test"
        case .setup: "Setup Check"
        case .details: "Device Details"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: "Your mice, the active profile, and what each maker recommends"
        case .performance: "Report rate and DPI, saved inside the mouse"
        case .pointer: "Pointer speed and acceleration on this Mac"
        case .scrolling: "Wheel direction, speed and smooth scrolling"
        case .buttons: "What the wheel click and side buttons do"
        case .profiles: "Named sets of settings: switch by hand or per app and game"
        case .gameMode: "Stay out of the way while you play"
        case .smoothness: "Measure stutter and dropped reports"
        case .setup: "Things on this Mac that affect your mouse"
        case .details: "Firmware, protocol and feature list"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .performance: "speedometer"
        case .pointer: "cursorarrow.motionlines"
        case .scrolling: "arrow.up.arrow.down"
        case .buttons: "hand.draw"
        case .profiles: "person.crop.rectangle.stack"
        case .gameMode: "gamecontroller"
        case .smoothness: "waveform.path.ecg"
        case .setup: "checklist"
        case .details: "cpu"
        }
    }

    /// Pages whose settings belong to a profile.
    var isProfileScoped: Bool { [.pointer, .scrolling, .buttons].contains(self) }
}

struct ContentView: View {
    @Bindable var model: MouseModel
    @Bindable var tester: SmoothnessTester
    @State private var selection: Pane = .dashboard

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                brandHeader
                List(selection: $selection) {
                    Section("Overview") { row(.dashboard) }
                    Section("Configure") {
                        ForEach([Pane.performance, .pointer, .scrolling, .buttons]) { row($0) }
                    }
                    Section("Profiles & Games") {
                        ForEach([Pane.profiles, .gameMode]) { row($0) }
                    }
                    Section("Tools") {
                        ForEach([Pane.smoothness, .setup, .details]) { row($0) }
                    }
                }
                .listStyle(.sidebar)
                footer
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if selection != .dashboard {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selection.title).font(.largeTitle.bold())
                            Text(selection.subtitle).foregroundStyle(.secondary)
                        }
                    }
                    if selection.isProfileScoped { EditingProfileBar(model: model) }
                    if let msg = model.message { Notice(text: msg, kind: .success) }
                    if let err = model.errorMessage { Notice(text: err, kind: .error) }
                    detail
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .task { await DevSnapshots.runIfRequested { selection = $0 } }
            .toolbar {
                ToolbarItem { profileMenu }
                ToolbarItem {
                    Button { Task { await model.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                        .help("Look for mice and read them again")
                        .disabled(model.busy)
                }
            }
        }
        .tint(Brand.accent)
    }

    private func row(_ p: Pane) -> some View {
        Label(p.title, systemImage: p.icon).tag(p)
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            BrandMark(size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(Brand.product).font(.headline)
                Text("by \(Brand.company)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 8) {
                Circle().fill(model.mice.isEmpty ? Color.orange : Color.green).frame(width: 7, height: 7)
                Text(model.mice.isEmpty ? "No mouse connected" : "\(model.mice.count) mouse\(model.mice.count == 1 ? "" : "s") connected")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { NSApp.orderFrontStandardAboutPanel(options: AboutPanel.options) } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("About KuriMouse")
            }
            Text("v\(Brand.version) · © 2026 \(Brand.company)").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var profileMenu: some View {
        Menu {
            Section("Switch profile") {
                ForEach(model.settings.profiles) { p in
                    Button { model.activateManually(p.id) } label: {
                        Label(p.name + (p.id == model.activeProfileID ? "  ✓" : ""), systemImage: p.symbol)
                    }
                }
            }
            Divider()
            Button("Manage Profiles…") { selection = .profiles }
        } label: {
            Label(model.activeProfile.name, systemImage: model.activeProfile.symbol)
                .labelStyle(.titleAndIcon)
        }
        .help(model.activeIsAutomatic ? "Active profile (switched on automatically for \(model.frontAppName ?? "an app"))" : "Active profile")
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .dashboard:
            DashboardPane(model: model) { selection = $0 }
        case .performance:
            switch model.phase {
            case .searching: ProgressView("Looking for your mouse…").frame(maxWidth: .infinity).padding(40)
            case .notFound: NotFoundView()
            case .ready:
                if model.selectedHasHardwareControl {
                    PerformancePane(model: model)
                } else {
                    HardwareElsewhereView(model: model)
                }
            }
        case .pointer: PointerPane(model: model)
        case .scrolling: ScrollingPane(model: model)
        case .buttons: ButtonsPane(model: model)
        case .profiles: ProfilesPane(model: model) { selection = $0 }
        case .gameMode: GameModePane(model: model)
        case .smoothness: SmoothnessPane(model: model, tester: tester)
        case .setup: ChecksSection(model: model)
        case .details:
            if let snap = model.snapshot, model.selectedHasHardwareControl {
                TechnicalSection(model: model, snapshot: snap)
            } else if let m = model.selectedMouse {
                Card(title: m.name, systemImage: "cpu") {
                    LabeledContent("Brand", value: m.brand?.name ?? "Unknown")
                    LabeledContent("Connection", value: m.connection)
                    LabeledContent("Vendor / product ID", value: m.key)
                    LabeledContent("Transport", value: m.interface.transport)
                    if let b = m.brand { MakerAppLine(brand: b) }
                }
            } else {
                NotFoundView()
            }
        }
    }
}

/// Performance page for mice whose hardware KuriMouse can't program: point to the maker's app.
struct HardwareElsewhereView: View {
    let model: MouseModel
    var body: some View {
        Card(title: "\(model.selectedName): hardware settings", systemImage: "speedometer") {
            Text("KuriMouse programs report rate and DPI directly on Logitech mice. For this mouse, set those in the maker's software (or with the mouse's own buttons). Pointer speed, scrolling, buttons, gestures, profiles and Game Mode in KuriMouse work with it as usual.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let b = model.selectedMouse?.brand { MakerAppLine(brand: b) }
        }
    }
}

enum AboutPanel {
    @MainActor static var options: [NSApplication.AboutPanelOptionKey: Any] {
        let credits = NSAttributedString(
            string: "Mouse configuration for macOS: hardware settings, pointer, scrolling, buttons, gestures and per-game profiles.\n\nBuilt to be fair-play safe: no macros, no input injection in games.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        return [
            .applicationName: Brand.product,
            .applicationVersion: Brand.version,
            .version: "Build \(Brand.build)",
            .credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "© 2026 \(Brand.company). All rights reserved.",
        ]
    }
}

struct NotFoundView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "questionmark.circle").font(.largeTitle).foregroundStyle(.secondary)
            Text("No Logitech mouse answered").font(.headline)
            Text("Make sure the mouse is switched on and its receiver is plugged in, then press Refresh. Moving the mouse wakes it up.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}

/// Developer aid: with KURI_SNAPSHOT_DIR set, visit every page, save a PNG of the window for each,
/// then quit. Renders only KuriMouse's own window, so it needs no screen-recording permission.
enum DevSnapshots {
    @MainActor
    static func runIfRequested(select: (Pane) -> Void) async {
        guard let dir = ProcessInfo.processInfo.environment["KURI_SNAPSHOT_DIR"] else { return }
        if let size = ProcessInfo.processInfo.environment["KURI_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap({ Double($0) }),
           size.count == 2, let window = NSApp.windows.first(where: { $0.isVisible }) {
            window.setContentSize(NSSize(width: size[0], height: size[1]))
        }
        try? await Task.sleep(for: .seconds(4)) // let the mouse load
        for pane in Pane.allCases {
            select(pane)
            try? await Task.sleep(for: .milliseconds(900))
            guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(pane.rawValue).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        // The menu-bar panel, rendered in an offscreen window.
        let host = NSHostingView(rootView: MenuBarView(model: AppState.shared.model).background(Color(nsColor: .windowBackgroundColor)))
        host.frame.size = host.fittingSize
        let panel = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.contentView = host
        try? await Task.sleep(for: .milliseconds(500))
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("menubar.png"))
        }
        NSApp.terminate(nil)
    }
}
