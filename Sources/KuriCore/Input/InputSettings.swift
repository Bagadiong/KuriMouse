import Foundation

/// What a mouse button does. Every action is one press → one action (no macros, no repeats,
/// no timing), so nothing here gives an in-game advantage.
public enum ButtonAction: String, Codable, CaseIterable, Sendable, Identifiable {
    case standard
    case back
    case forward
    case middleClick
    case missionControl
    case appExpose
    case showDesktop
    case disabled

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .standard: "Default"
        case .back: "Back (⌘[)"
        case .forward: "Forward (⌘])"
        case .middleClick: "Middle click"
        case .missionControl: "Mission Control"
        case .appExpose: "App windows"
        case .showDesktop: "Show desktop"
        case .disabled: "Do nothing"
        }
    }
}

/// Settings for KuriMouse's input engine (scrolling and buttons). Mouse wheels only; trackpads untouched.
public struct InputSettings: Codable, Equatable, Sendable {
    /// Scroll the opposite way to the trackpad (macOS ties both to one "natural scrolling" switch).
    public var reverseMouseScroll = false
    /// Multiplier for wheel scrolling distance.
    public var scrollSpeed = 1.0
    /// Actions for mouse buttons by macOS button number (2 = wheel click, 3 = back side, 4 = forward side).
    public var buttonActions: [Int: ButtonAction] = [:]
    /// Trackpad-style gliding scroll for the mouse wheel.
    public var smoothScrolling = false
    /// 0 = short, snappy glide … 1 = long, floaty glide.
    public var smoothness = 0.5
    /// Hold this button (macOS number: 2 wheel, 3 back, 4 forward) and move the mouse for gestures. nil = off.
    public var gestureButton: Int?
    public var gameModeEnabled = true
    /// Bundle-ID prefixes or app names that turn on Game Mode while they are in front.
    public var gameApps: [String] = InputSettings.defaultGameApps

    public static let scrollSpeedRange: ClosedRange<Double> = 0.25...4
    public static let defaultGameApps = [
        "com.riotgames.", "com.valvesoftware.cs2", "com.valvesoftware.dota2", "cs2", "dota2",
        "com.blizzard.", "com.epicgames.", "com.activision.", "com.ea.",
    ]

    public init() {}

    public func action(forButton n: Int) -> ButtonAction { buttonActions[n] ?? .standard }

    /// True when nothing would be changed, so the engine can stay off.
    public var isPassthrough: Bool {
        !reverseMouseScroll && abs(scrollSpeed - 1) < 0.001 && !smoothScrolling && gestureButton == nil
            && buttonActions.values.allSatisfy { $0 == .standard }
    }

    public func isGame(bundleID: String?, name: String?) -> Bool {
        AppMatcher.matches(gameApps, bundleID: bundleID, name: name)
    }

    // Codable with string keys (JSON object keys must be strings).
    enum CodingKeys: String, CodingKey { case reverseMouseScroll, scrollSpeed, buttonActions, smoothScrolling, smoothness, gestureButton, gameModeEnabled, gameApps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reverseMouseScroll = try c.decodeIfPresent(Bool.self, forKey: .reverseMouseScroll) ?? false
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? 1
        let raw = try c.decodeIfPresent([String: ButtonAction].self, forKey: .buttonActions) ?? [:]
        buttonActions = Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in Int(k).map { ($0, v) } })
        smoothScrolling = try c.decodeIfPresent(Bool.self, forKey: .smoothScrolling) ?? false
        smoothness = try c.decodeIfPresent(Double.self, forKey: .smoothness) ?? 0.5
        gestureButton = try c.decodeIfPresent(Int.self, forKey: .gestureButton)
        gameModeEnabled = try c.decodeIfPresent(Bool.self, forKey: .gameModeEnabled) ?? true
        gameApps = try c.decodeIfPresent([String].self, forKey: .gameApps) ?? Self.defaultGameApps
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(reverseMouseScroll, forKey: .reverseMouseScroll)
        try c.encode(scrollSpeed, forKey: .scrollSpeed)
        try c.encode(Dictionary(uniqueKeysWithValues: buttonActions.map { (String($0.key), $0.value) }), forKey: .buttonActions)
        try c.encode(smoothScrolling, forKey: .smoothScrolling)
        try c.encode(smoothness, forKey: .smoothness)
        try c.encodeIfPresent(gestureButton, forKey: .gestureButton)
        try c.encode(gameModeEnabled, forKey: .gameModeEnabled)
        try c.encode(gameApps, forKey: .gameApps)
    }
}

/// Scroll maths, separated from the event tap so it can be tested.
public struct ScrollTransform: Sendable {
    public var reverse: Bool
    public var speed: Double
    private var lineRemainder = 0.0

    public init(reverse: Bool, speed: Double) {
        self.reverse = reverse
        self.speed = speed
    }

    /// Whole-line delta: fractional parts carry over so slow speeds still scroll eventually.
    public mutating func lines(_ delta: Int) -> Int {
        let sign = reverse ? -1.0 : 1.0
        let exact = Double(delta) * speed * sign + lineRemainder
        let whole = exact.rounded(.towardZero)
        lineRemainder = exact - whole
        return Int(whole)
    }

    public func continuous(_ delta: Double) -> Double {
        delta * speed * (reverse ? -1 : 1)
    }
}

/// Matches an app against entries that are bundle IDs, bundle-ID prefixes ending in ".", or app names.
public enum AppMatcher {
    public static func matches(_ entries: [String], bundleID: String?, name: String?) -> Bool {
        let id = bundleID?.lowercased() ?? "", n = name?.lowercased() ?? ""
        return entries.contains { raw in
            let g = raw.lowercased().trimmingCharacters(in: .whitespaces)
            guard !g.isEmpty else { return false }
            return g.hasSuffix(".") ? id.hasPrefix(g) : (id == g || id.hasPrefix(g + ".") || n == g)
        }
    }
}

/// A named set of settings: scrolling, buttons, gestures, pointer speed and (Logitech) DPI stage.
/// Switch to it by hand, or let it switch on automatically while one of its apps is in front.
public struct MouseProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// SF Symbol shown next to the name.
    public var symbol: String
    /// Scrolling, buttons and gestures. (Game Mode settings are global, not per profile.)
    public var input: InputSettings
    /// Per-mouse pointer speed (0…3) keyed by "vvvv:pppp"; absent = follow macOS.
    public var pointerSpeed: [String: Double]
    /// Switch a Logitech mouse to this saved DPI stage (0-based) while the profile is active; nil = leave it.
    public var dpiStage: Int?
    /// Apps/games that turn this profile on while they're in front (bundle IDs, "prefix.", or names).
    public var apps: [String]

    public init(id: UUID = UUID(), name: String, symbol: String = "slider.horizontal.3", input: InputSettings = InputSettings(),
                pointerSpeed: [String: Double] = [:], dpiStage: Int? = nil, apps: [String] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.input = input
        self.pointerSpeed = pointerSpeed
        self.dpiStage = dpiStage
        self.apps = apps
    }

    public static let defaultID = UUID(uuidString: "00000000-0000-0000-0000-00000000D0EF")!
    public var isDefault: Bool { id == Self.defaultID }

    public static let symbols = ["slider.horizontal.3", "gamecontroller", "scope", "paintbrush", "doc.text", "film", "chevron.left.forwardslash.chevron.right", "music.note", "bolt", "star"]
}

/// Everything KuriMouse keeps between launches. Settings stored inside the mouse are not here.
public struct KuriSettings: Codable, Equatable, Sendable {
    /// profiles[0] is always the Default profile.
    public var profiles: [MouseProfile] = [MouseProfile(id: MouseProfile.defaultID, name: "Default", symbol: "house")]
    /// The profile chosen by hand (used when no profile's app is in front).
    public var manualProfileID: UUID = MouseProfile.defaultID
    public var gameModeEnabled = true
    public var gameApps: [String] = InputSettings.defaultGameApps

    public init() {}

    // MARK: Profiles

    public func profile(_ id: UUID) -> MouseProfile? { profiles.first { $0.id == id } }

    public mutating func update(_ id: UUID, _ change: (inout MouseProfile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        change(&profiles[i])
    }

    /// Which profile applies now: one assigned to the app in front, otherwise the manual choice.
    public func resolve(bundleID: String?, name: String?) -> (profile: MouseProfile, automatic: Bool) {
        if let p = profiles.first(where: { !$0.apps.isEmpty && AppMatcher.matches($0.apps, bundleID: bundleID, name: name) }) {
            return (p, true)
        }
        return (profile(manualProfileID) ?? profiles[0], false)
    }

    /// Engine settings for a profile, with the global Game Mode settings filled in.
    public func engineSettings(for p: MouseProfile) -> InputSettings {
        var s = p.input
        s.gameModeEnabled = gameModeEnabled
        s.gameApps = gameApps
        return s
    }

    @discardableResult
    public mutating func addProfile(named name: String, copying source: MouseProfile? = nil) -> MouseProfile {
        var p = source ?? MouseProfile(name: name)
        p.id = UUID()
        p.name = name
        if source == nil { p.symbol = "slider.horizontal.3" }
        p.apps = []
        profiles.append(p)
        return p
    }

    public mutating func deleteProfile(_ id: UUID) {
        guard id != MouseProfile.defaultID else { return }
        profiles.removeAll { $0.id == id }
        if manualProfileID == id { manualProfileID = MouseProfile.defaultID }
    }

    // MARK: Default-profile shortcuts (and the pre-profiles settings layout)

    /// The Default profile's input settings, with global Game Mode fields.
    public var input: InputSettings {
        get { engineSettings(for: profiles[0]) }
        set {
            profiles[0].input = newValue
            gameModeEnabled = newValue.gameModeEnabled
            gameApps = newValue.gameApps
        }
    }

    public var pointerSpeed: [String: Double] {
        get { profiles[0].pointerSpeed }
        set { profiles[0].pointerSpeed = newValue }
    }

    enum CodingKeys: String, CodingKey { case profiles, manualProfileID, gameModeEnabled, gameApps, input, pointerSpeed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let profiles = try c.decodeIfPresent([MouseProfile].self, forKey: .profiles), !profiles.isEmpty {
            self.profiles = profiles
            if !profiles.contains(where: \.isDefault) {
                self.profiles.insert(MouseProfile(id: MouseProfile.defaultID, name: "Default", symbol: "house"), at: 0)
            }
            manualProfileID = try c.decodeIfPresent(UUID.self, forKey: .manualProfileID) ?? MouseProfile.defaultID
            gameModeEnabled = try c.decodeIfPresent(Bool.self, forKey: .gameModeEnabled) ?? true
            gameApps = try c.decodeIfPresent([String].self, forKey: .gameApps) ?? InputSettings.defaultGameApps
        } else {
            // Settings saved before profiles existed: they become the Default profile.
            let legacy = try c.decodeIfPresent(InputSettings.self, forKey: .input) ?? InputSettings()
            let speeds = try c.decodeIfPresent([String: Double].self, forKey: .pointerSpeed) ?? [:]
            profiles = [MouseProfile(id: MouseProfile.defaultID, name: "Default", symbol: "house", input: legacy, pointerSpeed: speeds)]
            gameModeEnabled = legacy.gameModeEnabled
            gameApps = legacy.gameApps
        }
        if self.profile(manualProfileID) == nil { manualProfileID = MouseProfile.defaultID }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profiles, forKey: .profiles)
        try c.encode(manualProfileID, forKey: .manualProfileID)
        try c.encode(gameModeEnabled, forKey: .gameModeEnabled)
        try c.encode(gameApps, forKey: .gameApps)
    }

    public static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KuriMouse/settings.json")
    }

    public static func load(from url: URL = fileURL) -> KuriSettings {
        guard let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(KuriSettings.self, from: data) else { return KuriSettings() }
        return s
    }

    public func save(to url: URL = fileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
