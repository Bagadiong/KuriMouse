import KuriCore
import SwiftUI

/// Home page: the selected mouse at a glance, every connected mouse, and what its maker recommends.
struct DashboardPane: View {
    @Bindable var model: MouseModel
    var openPane: (Pane) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero
            if model.selectedMouse != nil { stats }
            devices
        }
    }

    // MARK: Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: 20) {
            ZStack {
                Circle().fill(.white.opacity(0.18)).frame(width: 96, height: 96)
                Image(systemName: "computermouse.fill").font(.system(size: 44, weight: .medium)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(model.selectedMouse?.brand?.name.uppercased() ?? (model.phase == .searching ? "LOOKING FOR MICE" : "NO MOUSE"))
                    .font(.caption.weight(.bold)).tracking(1.5).foregroundStyle(.white.opacity(0.8))
                Text(model.selectedMouse == nil ? "Connect a mouse" : model.selectedName)
                    .font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                HStack(spacing: 8) {
                    if let m = model.selectedMouse {
                        heroPill(m.connection, "dot.radiowaves.left.and.right")
                        heroPill(m.support == .full ? "Full hardware control" : "Pointer, scroll & buttons", m.support == .full ? "checkmark.seal.fill" : "cursorarrow")
                    }
                    if let b = model.snapshot?.battery, model.selectedMouse?.support == .full {
                        heroPill(b.label, "battery.75")
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("ACTIVE PROFILE").font(.caption2.weight(.bold)).tracking(1.2).foregroundStyle(.white.opacity(0.75))
                Label(model.activeProfile.name, systemImage: model.activeProfile.symbol).font(.headline).foregroundStyle(.white)
                if model.activeIsAutomatic, let app = model.frontAppName {
                    Text("Switched on for \(app)").font(.caption).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.heroGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func heroPill(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(.white)
            .background(.white.opacity(0.18), in: Capsule())
    }

    // MARK: Stats

    private var stats: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                if model.selectedHasHardwareControl {
                    StatTile(value: model.liveDPI.map { "\($0)" } ?? "–", label: model.liveStage.map { "DPI · stage \($0 + 1)" } ?? "DPI", systemImage: "scope")
                    StatTile(value: model.savedReportRateHz.map { "\($0) Hz" } ?? "–", label: "Report rate (in the mouse)", systemImage: "dot.radiowaves.left.and.right")
                }
                StatTile(value: model.pointerIsRaw ? "Raw 1:1" : String(format: "%.2f", model.pointerSpeed), label: "Pointer speed", systemImage: "cursorarrow.motionlines")
                StatTile(value: model.settings.gameModeEnabled ? "On" : "Off", label: gameLabel, systemImage: "gamecontroller")
            }
        }
    }

    private var gameLabel: String {
        if case let .pausedForGame(name) = model.engineStatus { return "Game Mode · \(name)" }
        return "Game Mode"
    }

    // MARK: Devices

    private var devices: some View {
        Card(title: "Connected mice", systemImage: "cable.connector") {
            if model.mice.isEmpty {
                Text("No external mouse found. Plug in a mouse or its receiver, or connect it over Bluetooth.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.mice) { m in
                DeviceRow(mouse: m, isSelected: m.key == model.selectedMouse?.key, name: m.key == model.selectedMouse?.key ? model.selectedName : m.name) {
                    model.selectMouse(m.key)
                } configure: {
                    model.selectMouse(m.key)
                    openPane(m.support == .full ? .performance : .pointer)
                }
                if m.id != model.mice.last?.id { Divider() }
            }
        }
    }
}

struct DeviceRow: View {
    let mouse: ConnectedMouse
    let isSelected: Bool
    let name: String
    var select: () -> Void
    var configure: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "computermouse")
                .font(.title2)
                .foregroundStyle(isSelected ? Brand.accent : .secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(name).font(.headline)
                    if isSelected { Pill(text: "Selected", tint: Brand.accent) }
                    Pill(text: mouse.support == .full ? "Full control" : "Standard", systemImage: mouse.support == .full ? "checkmark.seal.fill" : nil,
                         tint: mouse.support == .full ? .green : .secondary)
                }
                Text("\(mouse.brand?.name ?? "Unknown brand") · \(mouse.connection) · \(mouse.key)")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                if let brand = mouse.brand { MakerAppLine(brand: brand, fullControl: mouse.support == .full) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Button("Configure", action: configure).buttonStyle(.borderedProminent)
                if !isSelected { Button("Select", action: select) }
            }
        }
        .padding(.vertical, 4)
    }
}

/// "Maker's app: SteelSeries GG · Mac app available [Get]"
struct MakerAppLine: View {
    let brand: MouseBrand
    var fullControl = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "shippingbox").foregroundStyle(.secondary)
                Text(brand.appName.map { "Maker's app: \($0)" } ?? "Maker's app: none needed").font(.callout)
                Pill(text: brand.macSupport.label, tint: color)
                if let url = brand.appURL {
                    Link(brand.macSupport == .windowsOnly ? "Website" : "Get it", destination: url).font(.callout)
                }
            }
            if let note = brand.note {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if !fullControl, brand.isGamingBrand {
                Text("Use the maker's app for DPI, report rate and lighting; KuriMouse handles pointer, scrolling, buttons, gestures and profiles on top.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var color: Color {
        switch brand.macSupport {
        case .macApp, .builtIn, .noSoftware: .green
        case .macPreview: .yellow
        case .windowsOnly: .orange
        case .unknown: .secondary
        }
    }
}
