import AppKit
import KuriCore
import SwiftUI

/// Create, name and switch profiles; tie them to apps and games.
struct ProfilesPane: View {
    @Bindable var model: MouseModel
    var openPane: (Pane) -> Void
    @State private var confirmDelete: MouseProfile?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            list.frame(width: 270)
            ProfileEditor(model: model, openPane: openPane, confirmDelete: $confirmDelete)
        }
        .alert("Delete “\(confirmDelete?.name ?? "")”?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let p = confirmDelete { model.deleteProfile(p.id) }; confirmDelete = nil }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("Its settings and app assignments will be removed. Settings saved inside the mouse are not affected.")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.settings.profiles) { p in
                Button { model.edit(p.id) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.symbol)
                            .frame(width: 30, height: 30)
                            .foregroundStyle(p.id == model.editingProfileID ? .white : Brand.accent)
                            .background((p.id == model.editingProfileID ? Brand.accent : Brand.accent.opacity(0.12)), in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.headline).lineLimit(1)
                            Text(subtitle(p)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if p.id == model.activeProfileID { Pill(text: "Active", tint: .green) }
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                    .background(p.id == model.editingProfileID ? Color.secondary.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button { model.addProfile() } label: { Label("New Profile", systemImage: "plus") }
                Button { model.addProfile(copying: model.editing) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            }
            .padding(.top, 4)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.secondary.opacity(0.15)))
    }

    private func subtitle(_ p: MouseProfile) -> String {
        if p.isDefault { return "Fallback" }
        if p.apps.isEmpty { return "Manual" }
        return "Auto: " + p.apps.map(ProfileEditor.displayName).joined(separator: ", ")
    }
}

struct ProfileEditor: View {
    @Bindable var model: MouseModel
    var openPane: (Pane) -> Void
    @Binding var confirmDelete: MouseProfile?
    @State private var newApp = ""

    var body: some View {
        let p = model.editing
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Profile", systemImage: p.symbol) {
                HStack {
                    TextField("Name", text: Binding(get: { model.editing.name }, set: { v in model.updateProfile(p.id) { $0.name = v } }))
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                        .disabled(p.isDefault)
                    Picker("", selection: Binding(get: { model.editing.symbol }, set: { v in model.updateProfile(p.id) { $0.symbol = v } })) {
                        ForEach(MouseProfile.symbols + ["house"], id: \.self) { Image(systemName: $0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 70)
                }
                HStack(spacing: 10) {
                    if p.id == model.activeProfileID {
                        Pill(text: model.activeIsAutomatic ? "Active (switched on by \(model.frontAppName ?? "an app"))" : "Active", systemImage: "checkmark.circle.fill", tint: .green)
                    } else {
                        Button("Use This Profile Now") { model.activateManually(p.id) }.buttonStyle(.borderedProminent)
                    }
                    Spacer()
                    if !p.isDefault {
                        Button(role: .destructive) { confirmDelete = p } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }

            Card(title: "What this profile sets", systemImage: "slider.horizontal.3") {
                summaryRow("Pointer speed", value: pointerSummary(p), pane: .pointer)
                Divider()
                summaryRow("Scrolling", value: scrollSummary(p.input), pane: .scrolling)
                Divider()
                summaryRow("Buttons & gestures", value: buttonSummary(p.input), pane: .buttons)
                if model.selectedHasHardwareControl {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("DPI stage")
                            Text("Switches the mouse to a saved stage while this profile is on (nothing is written to the mouse).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(get: { model.editing.dpiStage ?? -1 },
                                                      set: { v in model.updateProfile(p.id) { $0.dpiStage = v < 0 ? nil : v } })) {
                            Text("Don't change").tag(-1)
                            ForEach(Array(model.savedStages.enumerated()), id: \.offset) { i, dpi in
                                Text("Stage \(i + 1) · \(dpi) DPI").tag(i)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 190)
                    }
                }
            }

            if p.isDefault {
                Card(title: "When it's used", systemImage: "app.badge.checkmark") {
                    Text("Default is the fallback: it's used whenever you haven't picked another profile and no app with its own profile is in front. To switch settings for a specific game or app, create a new profile and add the app to it.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { model.addProfile() } label: { Label("New Profile", systemImage: "plus") }
                }
            } else {
            Card(title: "Switch on automatically", systemImage: "app.badge.checkmark") {
                Text("While one of these apps or games is in front, this profile turns on by itself; when you leave it, your chosen profile comes back.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if p.apps.isEmpty {
                    Text(p.isDefault ? "The Default profile is used whenever no other profile applies." : "No apps yet. This profile is only used when you pick it.")
                        .font(.callout).foregroundStyle(.tertiary)
                }
                ForEach(p.apps, id: \.self) { a in
                    HStack {
                        appIcon(a)
                        Text(Self.displayName(a))
                        Text(a).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Spacer()
                        Button { model.updateProfile(p.id) { $0.apps.removeAll { $0 == a } } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Menu {
                        Section("Games on this Mac") {
                            ForEach(Self.installedGames, id: \.id) { g in
                                Button(g.name) { add(g.id) }
                            }
                        }
                        Section("Running apps") {
                            ForEach(Self.runningApps, id: \.id) { a in
                                Button(a.name) { add(a.id) }
                            }
                        }
                    } label: { Label("Add App or Game", systemImage: "plus") }
                    .fixedSize()
                    TextField("or bundle ID / app name", text: $newApp).textFieldStyle(.roundedBorder).onSubmit { add(newApp) }
                    Button("Add") { add(newApp) }.disabled(newApp.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if model.settings.gameModeEnabled, p.apps.contains(where: { model.settings.gameApps.contains($0) || AppMatcher.matches(model.settings.gameApps, bundleID: $0, name: nil) }) {
                    Notice(text: "Game Mode is on, so in these games only this profile's pointer speed and DPI stage apply. Scrolling, button and gesture changes stay off so the game gets your mouse untouched.", kind: .info)
                }
            }
            }
        }
    }

    private func add(_ raw: String) {
        let v = raw.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        model.updateProfile(model.editingProfileID) { if !$0.apps.contains(v) { $0.apps.append(v) } }
        newApp = ""
    }

    private func summaryRow(_ title: String, value: String, pane: Pane) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Edit") { openPane(pane) }
        }
    }

    private func pointerSummary(_ p: MouseProfile) -> String {
        guard let key = model.mouseKey, let v = p.pointerSpeed[key] else { return "Follows macOS" }
        return String(format: "%.2f for %@", v, model.selectedName)
    }

    private func scrollSummary(_ i: InputSettings) -> String {
        var parts: [String] = []
        if i.smoothScrolling { parts.append("smooth") }
        if i.reverseMouseScroll { parts.append("reversed") }
        if abs(i.scrollSpeed - 1) > 0.01 { parts.append(String(format: "%.2f× speed", i.scrollSpeed)) }
        return parts.isEmpty ? "macOS default" : parts.joined(separator: ", ").capitalizedFirst
    }

    private func buttonSummary(_ i: InputSettings) -> String {
        var parts = i.buttonActions.filter { $0.value != .standard }.sorted { $0.key < $1.key }.map { "button \($0.key + 1): \($0.value.label)" }
        if let g = i.gestureButton { parts.append("gestures on button \(g + 1)") }
        return parts.isEmpty ? "macOS default" : parts.joined(separator: ", ").capitalizedFirst
    }

    @ViewBuilder
    private func appIcon(_ id: String) -> some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: id.hasSuffix(".") ? "square.stack.3d.up" : "app").frame(width: 20, height: 20).foregroundStyle(.secondary)
        }
    }

    static func displayName(_ id: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
           let name = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String { return name }
        if id.hasSuffix(".") { return "All \(id.split(separator: ".").dropFirst().first.map(String.init)?.capitalized ?? id) apps" }
        return id
    }

    static var runningApps: [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { a in a.bundleIdentifier.map { ($0, a.localizedName ?? $0) } }
            .sorted { $0.name < $1.name }
    }

    /// Known games found on this Mac (League's in-game client, Steam games, etc.).
    static var installedGames: [(id: String, name: String)] {
        var out: [(String, String)] = []
        let known: [(String, String)] = [
            ("com.riotgames.", "League of Legends (client and game)"),
            ("com.riotgames.LeagueofLegends.GameClient", "League of Legends (in match only)"),
            ("com.valvesoftware.cs2", "Counter-Strike 2"),
            ("com.valvesoftware.dota2", "Dota 2"),
            ("cs2", "Counter-Strike 2 (by name)"),
        ]
        for (id, name) in known {
            if id.hasSuffix(".") || NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil || !id.contains(".") {
                out.append((id, name))
            }
        }
        return out.map { (id: $0.0, name: $0.1) }
    }
}

/// Shown at the top of Pointer / Scrolling / Buttons: which profile those changes go into.
struct EditingProfileBar: View {
    @Bindable var model: MouseModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.editing.symbol).foregroundStyle(Brand.accent)
            Text("Editing profile").foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { model.editingProfileID }, set: { model.edit($0) })) {
                ForEach(model.settings.profiles) { p in Label(p.name, systemImage: p.symbol).tag(p.id) }
            }
            .labelsHidden()
            .fixedSize()
            if model.isEditingActive {
                Pill(text: "Active now", systemImage: "checkmark.circle.fill", tint: .green)
            } else {
                Pill(text: "Not active: changes apply when it's on", tint: .orange)
            }
            Spacer()
        }
        .padding(10)
        .background(Brand.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
