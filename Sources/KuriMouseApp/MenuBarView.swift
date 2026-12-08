import KuriCore
import SwiftUI

/// The menu-bar panel: what the mouse is doing now, quick DPI switching, Game Mode, Start at Login.
struct MenuBarView: View {
    @Bindable var model: MouseModel
    @State private var login = LoginItem()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            HStack {
                Text("Profile").foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(get: { model.activeProfileID }, set: { model.activateManually($0) })) {
                    ForEach(model.settings.profiles) { p in Label(p.name, systemImage: p.symbol).tag(p.id) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .font(.callout)
            if model.activeIsAutomatic, let app = model.frontAppName {
                Text("Switched on automatically for \(app)").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            if model.phase == .ready, model.selectedHasHardwareControl {
                dpiSection
                HStack {
                    Text("Report rate").foregroundStyle(.secondary)
                    Spacer()
                    Text(model.savedReportRateHz.map { "\($0) Hz" } ?? "–").monospacedDigit()
                }
                .font(.callout)
                Divider()
            }
            Toggle(isOn: Binding(get: { model.settings.gameModeEnabled },
                                 set: { v in model.setGameMode(v) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Game Mode")
                    EngineStatusLine(status: model.engineStatus).font(.caption)
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: Binding(get: { login.isEnabled }, set: { login.set($0) })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Start at Login")
                    Text(login.needsApproval ? "Approve KuriMouse in System Settings → Login Items" : "Runs in the menu bar, no window")
                        .font(.caption).foregroundStyle(login.needsApproval ? .orange : .secondary)
                }
            }
            .toggleStyle(.switch)
            if let e = login.error { Text(e).font(.caption).foregroundStyle(.red) }
            Divider()
            HStack {
                Button("Open KuriMouse…") {
                    AppDelegate.showInDock(true)
                    openWindow(id: "main")
                    NSApp.activate()
                }
                .keyboardShortcut("o")
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 300)
        .tint(Brand.accent)
        .onAppear {
            login.refresh()
            model.refreshStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark(size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.selectedMouse == nil ? (model.phase == .searching ? "Looking for your mouse…" : "No mouse found") : model.selectedName).font(.headline)
                if let b = model.snapshot?.battery {
                    Text("Battery \(b.label)").font(.caption).foregroundStyle(.secondary)
                } else if model.phase == .notFound {
                    Button("Try Again") { Task { await model.reconnect() } }.font(.caption)
                }
            }
        }
    }

    private var dpiSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("DPI").foregroundStyle(.secondary)
                Spacer()
                Text(model.liveDPI.map { "\($0)" } ?? "–").font(.title3.monospacedDigit().bold())
            }
            .font(.callout)
            HStack(spacing: 4) {
                ForEach(Array(model.savedStages.enumerated()), id: \.offset) { i, dpi in
                    Button {
                        model.switchLiveStage(i)
                    } label: {
                        Text(formatDPI(dpi))
                            .font(.caption.monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(model.liveStage == i ? Brand.accent : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(model.liveStage == i ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .help("Switch to stage \(i + 1)")
                }
            }
        }
    }
}
