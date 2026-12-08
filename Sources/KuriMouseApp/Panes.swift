import KuriCore
import SwiftUI

// MARK: - Performance (stored inside the mouse)

struct PerformancePane: View {
    @Bindable var model: MouseModel
    @State private var confirmSave = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !model.canEditOnboard {
                Notice(text: "This mouse isn't using onboard memory, so these settings can't be saved into it.", kind: .info)
            }
            reportRateCard
            dpiCard
            saveBar
        }
        .disabled(!model.canEditOnboard || model.busy)
        .alert("Save these settings into the mouse?", isPresented: $confirmSave) {
            Button("Save to Mouse") { Task { await model.saveToMouse() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("KuriMouse backs up the current profile first, writes the new one, then reads it back to check it. The settings stay in the mouse, so they work in every game and on every computer, even with KuriMouse closed.")
        }
    }

    private var reportRateCard: some View {
        Card(title: "Report rate", systemImage: "dot.radiowaves.left.and.right") {
            HStack(alignment: .firstTextBaseline) {
                Text("How many times per second the mouse sends its position").foregroundStyle(.secondary)
                Spacer()
                Text("\(model.draftRateHz) Hz").font(.title2.monospacedDigit().bold())
            }
            StepSlider(values: model.supportedRates, value: $model.draftRateHz, label: formatRate)
            let screenHz = SmoothnessTester.currentDisplayHz()
            let perFrame = Double(model.draftRateHz) / screenHz
            Text(rateAdvice(perFrame: perFrame, screenHz: screenHz))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rateAdvice(perFrame: Double, screenHz: Double) -> String {
        let base = String(format: "%.1f updates per frame on your %.0f Hz screen. ", perFrame, screenHz)
        switch model.draftRateHz {
        case ..<500: return base + "Light on the Mac. Movement can look slightly less even on the desktop, but some Mac games (League included) handle lower rates better. Compare in game."
        case 500: return base + "A middle ground: smooth on the desktop, light on the Mac."
        case 1000: return base + "The usual gaming setting. If League stutters, Riot recommends trying below 1000 Hz."
        default: return base + "Very high: every report is extra work for macOS and the game. Riot recommends below 1000 Hz for League on Mac if you see stutter."
        }
    }

    private var dpiCard: some View {
        Card(title: "Sensitivity (DPI) stages", systemImage: "scope") {
            HStack(alignment: .firstTextBaseline) {
                Text("Drag a point up or down, or use the sliders, then Save to Mouse. Click a stage's circle to switch the mouse to it; that stage is also the one it starts in.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                if let live = model.liveDPI {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(live) DPI").font(.title2.monospacedDigit().bold())
                        Text(model.liveStage.map { "in use now · stage \($0 + 1)" } ?? "in use now").font(.caption).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
            }
            if !model.draftStages.isEmpty {
                DPIStagesChart(stages: $model.draftStages, defaultStage: model.draftDefaultStage,
                               range: (model.dpiSupport.minimum ?? 100)...(model.dpiSupport.maximum ?? 25_600),
                               snap: { model.dpiSupport.snap($0) })
                ForEach(model.draftStages.indices, id: \.self) { i in
                    DPIStageRow(index: i, model: model)
                }
            }
            Text("Range \(model.dpiSupport.label) DPI. For League, many players use 800–1600 DPI with pointer acceleration off.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var saveBar: some View {
        HStack {
            if model.hasUnsavedMouseChanges {
                Label("Unsaved changes", systemImage: "pencil.circle.fill").foregroundStyle(.orange)
            } else {
                Label("Matches what's saved in the mouse", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Show Backups") { model.revealBackups() }
            Button("Discard") { model.discardMouseChanges() }.disabled(!model.hasUnsavedMouseChanges)
            Button("Save to Mouse") { confirmSave = true }
                .buttonStyle(.borderedProminent)
                .disabled(!model.hasUnsavedMouseChanges)
            if model.busy { ProgressView().controlSize(.small) }
        }
    }
}

struct DPIStageRow: View {
    let index: Int
    @Bindable var model: MouseModel

    var body: some View {
        let lo = Double(model.dpiSupport.minimum ?? 100), hi = Double(model.dpiSupport.maximum ?? 25_600)
        HStack(spacing: 12) {
            Button {
                model.activateStage(index)
            } label: {
                Image(systemName: model.draftDefaultStage == index ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(model.draftDefaultStage == index ? Brand.accent : .secondary)
            }
            .buttonStyle(.plain)
            .help("Use this stage (and start in it)")
            VStack(alignment: .leading, spacing: 0) {
                Text("Stage \(index + 1)")
                if model.liveStage == index { Text("in use").font(.caption2).foregroundStyle(.green) }
            }
            .frame(width: 58, alignment: .leading)
            LogSlider(range: lo...hi, value: Binding(
                get: { Double(model.draftStages[index]) },
                set: { model.draftStages[index] = Int($0) }
            ), snap: { Double(model.dpiSupport.snap(Int($0.rounded()))) })
            TextField("DPI", value: Binding(
                get: { model.draftStages[index] },
                set: { model.draftStages[index] = model.dpiSupport.snap($0) }
            ), format: .number.grouping(.never))
            .frame(width: 70)
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
        }
    }
}

// MARK: - Pointer

struct PointerPane: View {
    @Bindable var model: MouseModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Pointer speed", systemImage: "gauge.with.dots.needle.50percent") {
                if model.mouseInterface == nil {
                    Text("Connect a mouse to change its pointer speed.").foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.pointerOverridden ? "Custom speed set by KuriMouse (this mouse only)" : "Following macOS")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(model.pointerIsRaw ? "Raw 1:1" : String(format: "%.2f", model.pointerSpeed)).font(.title2.monospacedDigit().bold())
                    }
                    if model.pointerIsRaw {
                        Text("macOS is sending this mouse's movement straight to the cursor: no acceleration and no scaling, like Windows with “Enhance pointer precision” off. This is the most direct path for games. Change how fast the cursor moves with DPI on the Performance page.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Image(systemName: "tortoise").foregroundStyle(.secondary)
                        Slider(value: Binding(get: { model.pointerIsRaw ? 1 : model.pointerSpeed }, set: { model.setPointerSpeed($0) }), in: PointerControl.speedRange)
                        Image(systemName: "hare").foregroundStyle(.secondary)
                    }
                    if model.systemIsRaw && model.pointerOverridden {
                        Notice(text: "A custom speed adds a scaling step that raw mode doesn't have. For League and other games, Raw 1:1 with your DPI set on the Performance page is the cleaner choice.", kind: .info)
                    }
                    ResponseCurveChart(speed: model.pointerIsRaw ? 1 : model.pointerSpeed, accelerationOn: model.accelerationEnabled && !model.pointerIsRaw, curves: model.accelCurves) {
                        model.setPointerSpeed($0)
                    }
                    Text("Drag the line up or down to change speed. The dashed line is 1:1. Changes apply instantly and only to this mouse; your trackpad keeps its own speed.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Text(model.systemIsRaw ? "macOS setting for mice: Raw 1:1 (acceleration off)" : String(format: "macOS setting for mice: %.2f", model.systemPointerSpeed))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if model.pointerOverridden {
                            Button(model.systemIsRaw ? "Use Raw 1:1 (Recommended for Games)" : "Use macOS Setting") { model.useSystemPointerSpeed() }
                        }
                    }
                }
            }
            Card(title: "Pointer acceleration", systemImage: "chart.line.uptrend.xyaxis") {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.accelerationEnabled ? "On" : "Off").font(.title2.bold())
                        .foregroundStyle(model.accelerationEnabled ? .orange : .green)
                    Spacer()
                    Button("Change in System Settings…") { model.openMacMouseSettings() }
                }
                Text(model.accelerationEnabled
                     ? "Fast movements travel further than slow ones (the curved line). Comfortable for desktop work, but the same hand movement doesn't always land in the same place, which hurts aim. For games, turn it off."
                     : "The cursor moves in direct proportion to your hand (the straight line), so the same movement always lands in the same place. Recommended for games like League.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("macOS only allows System Settings to switch acceleration on or off, and it applies to every mouse. KuriMouse picks up the change automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Scrolling

struct ScrollingPane: View {
    @Bindable var model: MouseModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PermissionBanner(model: model)
            Card(title: "Direction", systemImage: "arrow.up.arrow.down") {
                Toggle(isOn: Binding(get: { model.editing.input.reverseMouseScroll },
                                     set: { v in model.updateInput { $0.reverseMouseScroll = v } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reverse the mouse wheel")
                        Text("macOS uses one “natural scrolling” setting for both trackpad and mouse. Turn this on to flip only the mouse wheel; the trackpad stays as it is.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
            }
            Card(title: "Smooth scrolling", systemImage: "wind") {
                Toggle(isOn: Binding(get: { model.editing.input.smoothScrolling },
                                     set: { v in model.updateInput { $0.smoothScrolling = v } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Glide like a trackpad or Magic Mouse")
                        Text("Each wheel notch becomes a smooth glide that eases to a stop. It scrolls the same distance as macOS, with the same speed-up when you scroll quickly; scroll the other way to stop the page.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                if model.editing.input.smoothScrolling {
                    HStack {
                        Text("Snappy").font(.caption).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { model.editing.input.smoothness },
                                              set: { v in model.updateInput { $0.smoothness = v } }), in: 0...1)
                        Text("Floaty").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Card(title: "Speed", systemImage: "gauge.with.dots.needle.33percent") {
                HStack(alignment: .firstTextBaseline) {
                    Text("How far the wheel scrolls compared with macOS (1.00× = same as macOS)").foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.2f×", model.editing.input.scrollSpeed)).font(.title2.monospacedDigit().bold())
                }
                HStack {
                    Text("0.25×").font(.caption).foregroundStyle(.secondary)
                    LogSlider(range: InputSettings.scrollSpeedRange, value: Binding(
                        get: { model.editing.input.scrollSpeed },
                        set: { v in model.updateInput { $0.scrollSpeed = abs(v - 1) < 0.06 ? 1 : (v * 100).rounded() / 100 } }
                    ))
                    Text("4×").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    EngineStatusLine(status: model.engineStatus)
                    Spacer()
                    Button("Reset") { model.updateInput { $0.scrollSpeed = 1; $0.reverseMouseScroll = false; $0.smoothScrolling = false; $0.smoothness = 0.5 } }
                }
            }
        }
    }
}

// MARK: - Buttons

struct ButtonsPane: View {
    @Bindable var model: MouseModel

    private let buttons: [(number: Int, name: String, detail: String)] = [
        (2, "Wheel click", "Pressing the scroll wheel"),
        (3, "Back side button", "The rear thumb button"),
        (4, "Forward side button", "The front thumb button"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PermissionBanner(model: model)
            Card(title: "Button actions", systemImage: "computermouse") {
                ForEach(buttons, id: \.number) { b in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(b.name)
                            Text(b.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { model.editing.input.action(forButton: b.number) },
                            set: { a in model.updateInput { $0.buttonActions[b.number] = a } }
                        )) {
                            ForEach(ButtonAction.allCases.filter { b.number != 2 || $0 != .middleClick }) { a in
                                Text(a.label).tag(a)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 200)
                    }
                    if b.number != buttons.last?.number { Divider() }
                }
                Text("Many Mac apps (Safari, Finder, Xcode) ignore the side buttons. Set them to Back and Forward to make them work everywhere.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    EngineStatusLine(status: model.engineStatus)
                    Spacer()
                    Button("Reset All") { model.updateInput { $0.buttonActions = [:] } }
                }
            }
            Card(title: "Gestures", systemImage: "hand.draw") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gesture button")
                        Text("Hold it and move the mouse, like swiping on a Magic Mouse. A quick press without moving still clicks normally.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Picker("", selection: Binding(get: { model.editing.input.gestureButton ?? 0 },
                                                  set: { v in model.updateInput { $0.gestureButton = v == 0 ? nil : v } })) {
                        Text("Off").tag(0)
                        Text("Wheel click").tag(2)
                        Text("Back side button").tag(3)
                        Text("Forward side button").tag(4)
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }
                if model.editing.input.gestureButton != nil {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow { Image(systemName: "arrow.left"); Text("Previous desktop") }
                        GridRow { Image(systemName: "arrow.right"); Text("Next desktop") }
                        GridRow { Image(systemName: "arrow.up"); Text("Mission Control") }
                        GridRow { Image(systemName: "arrow.down"); Text("App windows") }
                    }
                    .font(.callout)
                    Text("The pointer stays still while you hold the button. Desktop switching uses macOS's ⌃← / ⌃→ shortcuts (on by default in System Settings → Keyboard → Shortcuts → Mission Control).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Notice(text: "Fair play: each press does exactly one thing. KuriMouse has no macros, rapid-fire or timed sequences, and Game Mode turns these changes off while you play.", kind: .info)
        }
    }
}

// MARK: - Game Mode

struct GameModePane: View {
    @Bindable var model: MouseModel
    @State private var newEntry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Game Mode", systemImage: "gamecontroller") {
                Toggle(isOn: Binding(get: { model.settings.gameModeEnabled },
                                     set: { v in model.setGameMode(v) })) {
                    Text("Turn off KuriMouse's scroll and button changes while a game is in front")
                }
                .toggleStyle(.switch)
                EngineStatusLine(status: model.engineStatus)
                VStack(alignment: .leading, spacing: 6) {
                    Label("Keeps working in games: report rate and DPI (stored in the mouse) and pointer speed (a normal macOS setting).", systemImage: "checkmark")
                    Label("Paused in games: scroll direction/speed and button actions, so the game receives your mouse exactly as it is.", systemImage: "pause")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            Card(title: "Games", systemImage: "list.bullet") {
                Text("Apps whose ID or name matches an entry count as games. Entries ending in “.” match a whole publisher (e.g. com.riotgames. covers the League client and game).")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(model.settings.gameApps, id: \.self) { g in
                    HStack {
                        Text(g).font(.body.monospaced())
                        Spacer()
                        Button { model.updateGameApps { $0.removeAll { $0 == g } } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Menu("Add Running App") {
                        ForEach(runningApps, id: \.self) { id in
                            Button(id) { model.updateGameApps { if !$0.contains(id) { $0.append(id) } } }
                        }
                    }
                    .fixedSize()
                    TextField("or type a bundle ID / app name", text: $newEntry)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Defaults") { model.updateGameApps { $0 = InputSettings.defaultGameApps } }
                }
            }
        }
    }

    private var runningApps: [String] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
            .filter { $0 != Bundle.main.bundleIdentifier }
            .sorted()
    }

    private func add() {
        let v = newEntry.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        model.updateGameApps { if !$0.contains(v) { $0.append(v) } }
        newEntry = ""
    }
}

// MARK: - Smoothness test

struct SmoothnessPane: View {
    @Bindable var model: MouseModel
    @Bindable var tester: SmoothnessTester

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Smoothness test", systemImage: "waveform.path.ecg") {
                HStack {
                    if let hz = model.savedReportRateHz {
                        Text("Report rate in the mouse: \(hz) Hz").foregroundStyle(hz < 1000 ? .orange : .secondary)
                    }
                    Spacer()
                    if !tester.hasInputMonitoring {
                        Button("Allow Input Monitoring…") { tester.requestInputMonitoring() }
                            .help("Lets KuriMouse also time the raw reports coming from the receiver. Read-only: nothing is changed or sent.")
                    }
                    Button(tester.isRunning ? "Testing…" : "Start Test") { tester.start(hidppInterface: model.hidppInterface) }
                        .buttonStyle(.borderedProminent)
                        .disabled(tester.isRunning)
                }
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(tester.isRunning ? Brand.accent.opacity(0.10) : Color.secondary.opacity(0.06))
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(tester.isRunning ? Brand.accent : Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: tester.isRunning ? [] : [6]))
                    TrackingPad { tester.recordAppEvent($0) }
                    Group {
                        switch tester.state {
                        case .idle: Text("Press Start Test, then move the mouse in big circles inside this box for 5 seconds.")
                        case let .running(remaining): Text("Keep moving in circles… \(remaining)").font(.title3.monospacedDigit())
                        case .done: Text("Done. Change something (report rate, receiver position) and test again to compare.")
                        }
                    }
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding().allowsHitTesting(false)
                }
                .containerRelativeFrame(.vertical) { height, _ in max(height * 0.62, 420) }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) { results }
                    VStack(alignment: .leading, spacing: 12) { results }
                }
                if let note = tester.rawNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

extension SmoothnessPane {
    @ViewBuilder var results: some View {
        if let app = tester.appReport { ResultView(title: "What apps and games receive", report: app).frame(minWidth: 380) }
        if let raw = tester.rawReport { ResultView(title: "What the mouse sends (raw, from the receiver)", report: raw).frame(minWidth: 380) }
    }
}

struct ResultView: View {
    let title: String
    let report: SmoothnessReport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                Text(report.verdict.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.18), in: Capsule())
                    .foregroundStyle(color)
            }
            if report.verdict != .notEnoughData {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 4) {
                    GridRow {
                        Metric(label: "Reports / second", value: String(format: "%.0f", report.reportRateHz))
                        Metric(label: "Reports per frame (\(Int(report.displayHz.rounded())) Hz screen)", value: String(format: "%.1f", report.reportsPerFrame))
                    }
                    GridRow {
                        Metric(label: "Frame-to-frame unevenness", value: String(format: "%.0f%%", report.frameUnevennessPercent))
                        Metric(label: "Late or missing reports", value: String(format: "%.1f%%", report.dropoutPercent))
                    }
                    GridRow {
                        Metric(label: "Timing jitter", value: String(format: "%.2f ms", report.jitterMs))
                        Metric(label: "Worst 1% gap", value: String(format: "%.1f ms", report.p99IntervalMs))
                    }
                }
            }
            Text(report.explanation).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private var color: Color {
        switch report.verdict {
        case .smooth: .green
        case .okay: .yellow
        case .choppy: .orange
        case .notEnoughData: .secondary
        }
    }
}

struct Metric: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.body.monospacedDigit().bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Setup check

struct ChecksSection: View {
    @Bindable var model: MouseModel

    var body: some View {
        Card(title: "Setup check", systemImage: "checklist") {
            ForEach(model.checks) { c in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: icon(c.status)).foregroundStyle(color(c.status)).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).font(.callout.bold())
                        Text(c.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if let fix = c.fix {
                            Text("Fix: \(fix)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Button("Check Again") { model.checks = SystemChecks.runAll() }
        }
    }

    private func icon(_ s: SystemCheck.Status) -> String {
        switch s {
        case .ok: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    private func color(_ s: SystemCheck.Status) -> Color {
        switch s {
        case .ok: .green
        case .warning: .orange
        case .info: .blue
        }
    }
}

// MARK: - Device details

struct TechnicalSection: View {
    let model: MouseModel
    let snapshot: MouseModel.Snapshot

    var body: some View {
        Card(title: snapshot.name, systemImage: "cpu") {
            LabeledContent("Connection", value: snapshot.connection)
            LabeledContent("Protocol", value: snapshot.protocolVersion)
            ForEach(snapshot.firmware, id: \.self) { Text($0).font(.caption.monospaced()) }
            if let b = snapshot.battery { LabeledContent("Battery", value: b.label) }
            if let mode = snapshot.onboardMode { LabeledContent("Memory mode", value: mode.label) }
            if let p = snapshot.profile, let s = snapshot.profileSector {
                LabeledContent("Active profile", value: "sector \(s), checksum \(p.crcIsValid ? "valid" : "invalid")")
            }
            Button("Show Profile Backups") { model.revealBackups() }
            DisclosureGroup("Feature list (\(snapshot.features.count))") {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(snapshot.features, id: \.index) { f in
                        Text(String(format: "[%2d] 0x%04X  %@", f.index, f.id, f.name)).font(.caption.monospaced())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
