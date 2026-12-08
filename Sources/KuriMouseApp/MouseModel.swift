import AppKit
import IOKit
import KuriCore
import Observation

/// Everything the window shows and changes. HID++ work runs off the main thread.
@MainActor
@Observable
final class MouseModel {
    enum Phase: Equatable { case searching, notFound, ready }

    struct Snapshot: Sendable {
        var name: String
        var connection: String
        var protocolVersion: String
        var firmware: [String]
        var battery: BatteryStatus?
        var dpi: DPIInfo?
        var reportRate: ReportRateInfo?
        var onboardMode: OnboardMode?
        var profileSector: Int?
        var profile: OnboardProfile?
        var liveStage: Int?
        var features: [HIDPPFeatureEntry]
    }

    var phase: Phase = .searching
    var snapshot: Snapshot?
    var checks: [SystemCheck] = []
    var busy = false
    var message: String?
    var errorMessage: String?

    // MARK: Settings stored in the mouse (edited as a draft, then saved in one write)

    var draftRateHz = 1000
    var draftStages: [Int] = []
    var draftDefaultStage = 0

    var savedReportRateHz: Int? { snapshot?.profile?.reportRateHz }
    var savedStages: [Int] { snapshot?.profile?.dpiStages.map(\.x) ?? [] }
    var savedDefaultStage: Int { snapshot?.profile?.defaultDPIIndex ?? 0 }
    var supportedRates: [Int] { snapshot?.reportRate?.supportedHz ?? ReportRateInfo.extendedRatesHz }
    var dpiSupport: DPIInfo.Supported { snapshot?.dpi?.supported ?? .ranges([DPIInfo.Range(min: 100, max: 25_600, step: 50)]) }

    var hasUnsavedMouseChanges: Bool {
        guard snapshot?.profile != nil else { return false }
        return draftRateHz != savedReportRateHz || draftStages != savedStages || draftDefaultStage != savedDefaultStage
    }

    var canEditOnboard: Bool {
        guard let s = snapshot, s.onboardMode == .onboard, let p = s.profile, let sector = s.profileSector else { return false }
        return p.crcIsValid && sector >= 1 && sector < 0x100
    }

    // MARK: Settings kept by KuriMouse

    var settings = KuriSettings.load()
    let engine = InputEngine()
    var engineStatus: InputEngine.Status = .off

    // MARK: Profiles

    /// The profile that applies right now, and whether an app switched it on automatically.
    var activeProfileID: UUID = MouseProfile.defaultID
    var activeIsAutomatic = false
    var frontAppName: String?
    /// The profile the settings pages are editing (defaults to the active one).
    var editingProfileID: UUID = MouseProfile.defaultID

    var activeProfile: MouseProfile { settings.profile(activeProfileID) ?? settings.profiles[0] }
    var editing: MouseProfile { settings.profile(editingProfileID) ?? settings.profiles[0] }
    var isEditingActive: Bool { editingProfileID == activeProfileID }

    // MARK: Devices

    /// Every connected mouse, any brand.
    var mice: [ConnectedMouse] = []
    var selectedMouseKey: String?
    var selectedMouse: ConnectedMouse? { mice.first { $0.key == selectedMouseKey } ?? mice.first }
    /// KuriMouse can also control the selected mouse's hardware (Logitech HID++).
    var selectedHasHardwareControl: Bool { selectedMouse?.support == .full && connection != nil }

    /// The selected mouse's pointing interface (for pointer speed and raw measurements).
    var mouseInterface: HIDDeviceInfo? { selectedMouse?.interface }
    var pointerSpeed: Double = 1
    var systemPointerSpeed: Double = 1
    var accelerationEnabled = PointerControl.accelerationEnabled
    var accelCurves: [AccelCurve] = PointerControl.defaultCurves

    var mouseKey: String? { mouseInterface?.usbID }
    /// macOS is sending this mouse's movement straight to the cursor (acceleration off, no scaling).
    var pointerIsRaw: Bool { PointerControl.isRaw(pointerSpeed) }
    var systemIsRaw: Bool { PointerControl.isRaw(systemPointerSpeed) }
    var pointerOverridden: Bool { mouseKey.flatMap { editing.pointerSpeed[$0] } != nil }

    private var connection: LogitechConnection?
    var hidppInterface: HIDDeviceInfo? { connection?.interface }
    private var keeper: Timer?

    init() {
        engine.onStatusChange = { [weak self] s in self?.engineStatus = s }
        activeProfileID = settings.manualProfileID
        editingProfileID = activeProfileID
        engine.update(settings.engineSettings(for: activeProfile))
        engineStatus = engine.status
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyActiveProfile() }
        }
        // Re-apply KuriMouse's pointer speed if macOS resets it (reconnect, wake, System Settings),
        // and notice when the Accessibility permission gets granted.
        keeper = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.maintain() }
        }
    }

    var backupDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let safeName = (snapshot?.name ?? "mouse").replacingOccurrences(of: "/", with: "-")
        return base.appendingPathComponent("KuriMouse/Backups/\(safeName)", isDirectory: true)
    }

    // MARK: Reconnects

    private var notifyPort: IONotificationPortRef?
    private var arrivalIterator: io_iterator_t = 0
    private var reconnectTask: Task<Void, Never>?

    /// Drop the old connection and find the mouse again (after wake, or when a receiver is plugged in).
    func reconnect() async {
        connection?.device.transport.close()
        connection = nil
        await refresh()
    }

    /// Re-scan whenever a mouse appears (receiver plugged back in, mouse switched on, Bluetooth
    /// mouse connects). IOKit notification, no polling.
    func watchForReconnects() {
        guard notifyPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)
        let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary
        matching[kIOHIDPrimaryUsagePageKey] = 1
        matching[kIOHIDPrimaryUsageKey] = 2
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matching, { ctx, iterator in
            while case let s = IOIteratorNext(iterator), s != 0 { IOObjectRelease(s) }
            guard let ctx else { return }
            let model = Unmanaged<MouseModel>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { model.scheduleReconnect() }
        }, ctx, &arrivalIterator)
        while case let s = IOIteratorNext(arrivalIterator), s != 0 { IOObjectRelease(s) } // arm it
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(for: .seconds(2)) // a receiver registers several interfaces; wait for all
            guard !Task.isCancelled else { return }
            await reconnect()
        }
    }

    /// Switch the mouse to a saved DPI stage right now (menu bar). Doesn't touch the start stage.
    func switchLiveStage(_ index: Int) {
        guard let conn = connection else { return }
        Task {
            let result: (Int?, Int?) = await Task.detached {
                try? conn.device.setCurrentDPIStage(index)
                return ((try? conn.device.liveDPI()) ?? nil, try? conn.device.currentDPIStage())
            }.value
            if var snap = snapshot {
                if let dpi = result.0 { snap.dpi?.current = dpi }
                snap.liveStage = result.1
                snapshot = snap
            }
        }
    }

    /// Quick re-read of battery and live DPI for the menu bar.
    func refreshStatus() {
        guard let conn = connection else { return }
        Task {
            let r: (BatteryStatus?, Int?, Int?) = await Task.detached {
                ((try? conn.device.battery()) ?? nil, (try? conn.device.liveDPI()) ?? nil, try? conn.device.currentDPIStage())
            }.value
            guard var snap = snapshot else { return }
            if let b = r.0 { snap.battery = b }
            if let dpi = r.1 { snap.dpi?.current = dpi }
            if let st = r.2 { snap.liveStage = st }
            snapshot = snap
        }
    }

    // MARK: Loading

    func refresh() async {
        busy = true
        defer { busy = false }
        errorMessage = nil
        checks = SystemChecks.runAll()

        let existing = connection
        let result: (LogitechConnection, Snapshot)? = await Task.detached {
            let conn = existing ?? LogitechDiscovery.discover().first
            guard let conn else { return nil }
            return (conn, Self.readSnapshot(conn))
        }.value

        if let (conn, snap) = result {
            connection = conn
            apply(snapshot: snap)
        } else {
            connection = nil
            snapshot = nil
        }
        rescanMice()
        phase = mice.isEmpty ? .notFound : .ready
        loadPointer()
        applyActiveProfile()
    }

    /// List every connected mouse; the Logitech one KuriMouse talks HID++ to gets full support.
    func rescanMice() {
        let hidppLocations: Set<Int> = connection.map { [$0.interface.locationID] } ?? []
        var found = MouseScanner.connectedMice(hidppLocations: hidppLocations)
        // Use the real model name from the mouse instead of "USB Receiver".
        if let name = snapshot?.name, let i = found.firstIndex(where: { $0.support == .full }) {
            let m = found[i]
            found[i] = ConnectedMouse(key: m.key, interface: m.interface, name: name, brand: m.brand, connection: m.connection, support: .full)
        }
        mice = found
        if selectedMouseKey == nil || !found.contains(where: { $0.key == selectedMouseKey }) {
            selectedMouseKey = (found.first { $0.support == .full } ?? found.first)?.key
        }
    }

    func selectMouse(_ key: String) {
        selectedMouseKey = key
        loadPointer()
    }

    /// Display name for the selected mouse.
    var selectedName: String { selectedMouse?.name ?? snapshot?.name ?? "No mouse" }

    private func apply(snapshot snap: Snapshot) {
        snapshot = snap
        draftRateHz = snap.profile?.reportRateHz ?? 1000
        draftStages = snap.profile?.dpiStages.map(\.x) ?? []
        draftDefaultStage = snap.profile?.defaultDPIIndex ?? 0
    }

    nonisolated static func readSnapshot(_ c: LogitechConnection) -> Snapshot {
        let d = c.device
        let profile = try? d.activeOnboardProfile()
        return Snapshot(
            name: (try? d.name()) ?? c.interface.product,
            connection: c.viaReceiver ? "\(c.interface.product) (\(c.interface.usbID)), slot \(d.deviceIndex)" : "Direct USB connection",
            protocolVersion: "HID++ \(c.protocolMajor).\(c.protocolMinor)",
            firmware: (try? d.firmwareVersions()) ?? [],
            battery: try? d.battery(),
            dpi: try? d.dpiInfo(),
            reportRate: try? d.reportRateInfo(),
            onboardMode: try? d.onboardMode(),
            profileSector: profile?.sector,
            profile: profile?.profile,
            liveStage: try? d.currentDPIStage(),
            features: (try? d.featureTable()) ?? []
        )
    }

    // MARK: Saving to the mouse

    /// DPI the sensor is using right now, and which stage that is.
    var liveDPI: Int? { snapshot?.dpi?.current }
    var liveStage: Int? { snapshot?.liveStage }

    /// Choose the stage to use: the mouse switches to it right away if its value is already saved,
    /// and it becomes the start stage on the next Save.
    func activateStage(_ index: Int) {
        draftDefaultStage = index
        guard let conn = connection, draftStages == savedStages else { return }
        Task {
            let result: (Int?, Int?) = await Task.detached {
                try? conn.device.setCurrentDPIStage(index)
                return ((try? conn.device.liveDPI()) ?? nil, try? conn.device.currentDPIStage())
            }.value
            if var snap = snapshot {
                if let dpi = result.0 { snap.dpi?.current = dpi }
                snap.liveStage = result.1
                snapshot = snap
            }
        }
    }

    func discardMouseChanges() {
        if let snap = snapshot { apply(snapshot: snap) }
    }

    func saveToMouse() async {
        guard let conn = connection else { return }
        busy = true
        defer { busy = false }
        errorMessage = nil
        message = nil
        let changes = HIDPPDevice.OnboardChanges(
            reportRateHz: draftRateHz != savedReportRateHz ? draftRateHz : nil,
            dpiStages: draftStages != savedStages ? draftStages : nil,
            defaultDPIIndex: draftDefaultStage != savedDefaultStage ? draftDefaultStage : nil
        )
        let dir = backupDirectory
        let outcome: Result<(URL, Snapshot), Error> = await Task.detached {
            do {
                let backup = try conn.device.applyOnboardChanges(changes, backupDirectory: dir)
                return .success((backup, Self.readSnapshot(conn)))
            } catch {
                return .failure(error)
            }
        }.value
        switch outcome {
        case let .success((backup, snap)):
            apply(snapshot: snap)
            let live = snap.dpi.map { " The mouse is now running at \($0.current) DPI." } ?? ""
            message = "Saved in the mouse.\(live) The previous profile was backed up to \(backup.lastPathComponent)."
        case let .failure(error):
            errorMessage = "Couldn't save to the mouse: \(error)"
        }
    }

    func revealBackups() {
        NSWorkspace.shared.activateFileViewerSelecting([backupDirectory])
    }

    // MARK: Pointer

    func loadPointer() {
        systemPointerSpeed = PointerControl.systemSpeed()
        accelerationEnabled = PointerControl.accelerationEnabled
        if let m = mouseInterface {
            let curves = PointerControl.accelerationCurves(hidRegistryID: m.registryID)
            if !curves.isEmpty { accelCurves = curves }
            if let saved = editing.pointerSpeed[m.usbID] {
                pointerSpeed = saved
            } else {
                pointerSpeed = PointerControl.speed(vendorID: m.vendorID, productID: m.productID) ?? systemPointerSpeed
            }
        }
    }

    func setPointerSpeed(_ v: Double) {
        guard let m = mouseInterface else { return }
        let v = min(max(v, PointerControl.speedRange.lowerBound), PointerControl.speedRange.upperBound)
        pointerSpeed = v
        settings.update(editingProfileID) { $0.pointerSpeed[m.usbID] = v }
        if isEditingActive { PointerControl.setSpeed(v, vendorID: m.vendorID, productID: m.productID) }
        saveSettings()
    }

    /// Stop overriding: the mouse gets exactly what macOS gives every other mouse again
    /// (including raw mode, -1, when acceleration is off).
    func useSystemPointerSpeed() {
        guard let m = mouseInterface else { return }
        settings.update(editingProfileID) { $0.pointerSpeed[m.usbID] = nil }
        saveSettings()
        systemPointerSpeed = PointerControl.systemSpeed()
        pointerSpeed = systemPointerSpeed
        if isEditingActive { PointerControl.setSpeed(systemPointerSpeed, vendorID: m.vendorID, productID: m.productID) }
    }

    func openMacMouseSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Mouse-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func maintain() {
        accelerationEnabled = PointerControl.accelerationEnabled
        for m in mice {
            if let wanted = activeProfile.pointerSpeed[m.key],
               let actual = PointerControl.speed(vendorID: m.interface.vendorID, productID: m.interface.productID), abs(actual - wanted) > 0.001 {
                PointerControl.setSpeed(wanted, vendorID: m.interface.vendorID, productID: m.interface.productID)
            }
        }
        if engineStatus == .needsPermission, InputEngine.hasPermission { engine.reconcile() }
    }

    // MARK: Input engine settings

    /// Change scrolling/buttons/gestures of the profile being edited.
    func updateInput(_ change: (inout InputSettings) -> Void) {
        settings.update(editingProfileID) { change(&$0.input) }
        saveSettings()
        applyActiveProfile()
    }

    func updateProfile(_ id: UUID, _ change: (inout MouseProfile) -> Void) {
        settings.update(id, change)
        saveSettings()
        applyActiveProfile()
    }

    func setGameMode(_ on: Bool) {
        settings.gameModeEnabled = on
        saveSettings()
        applyActiveProfile()
    }

    func updateGameApps(_ change: (inout [String]) -> Void) {
        change(&settings.gameApps)
        saveSettings()
        applyActiveProfile()
    }

    // MARK: Profile switching

    /// Choose a profile by hand. It stays on until you pick another (apps with their own profile still switch).
    func activateManually(_ id: UUID) {
        settings.manualProfileID = id
        editingProfileID = id
        saveSettings()
        applyActiveProfile()
        loadPointer()
    }

    func edit(_ id: UUID) {
        editingProfileID = id
        loadPointer()
    }

    func addProfile(copying source: MouseProfile? = nil) {
        let base = source.map { "\($0.name) copy" } ?? "New Profile"
        var name = base, n = 2
        while settings.profiles.contains(where: { $0.name == name }) { name = "\(base) \(n)"; n += 1 }
        let p = settings.addProfile(named: name, copying: source)
        editingProfileID = p.id
        saveSettings()
    }

    func deleteProfile(_ id: UUID) {
        settings.deleteProfile(id)
        if editingProfileID == id { editingProfileID = activeProfileID == id ? MouseProfile.defaultID : activeProfileID }
        saveSettings()
        applyActiveProfile()
    }

    private var lastPointerOverrides: Set<String> = []
    private var lastAppliedStageProfile: UUID?

    /// Work out which profile applies (app in front, else manual) and apply it: engine settings,
    /// pointer speed per mouse, and the Logitech DPI stage.
    func applyActiveProfile() {
        let front = NSWorkspace.shared.frontmostApplication
        let isSelf = front?.bundleIdentifier == Bundle.main.bundleIdentifier
        // While KuriMouse itself is in front, keep whatever applied before (so editing doesn't flip profiles).
        let (p, auto) = isSelf ? (activeIsAutomatic ? activeProfile : (settings.profile(settings.manualProfileID) ?? settings.profiles[0]), activeIsAutomatic)
                               : settings.resolve(bundleID: front?.bundleIdentifier, name: front?.localizedName)
        if !isSelf { frontAppName = front?.localizedName }
        let changed = p.id != activeProfileID
        activeProfileID = p.id
        activeIsAutomatic = auto
        engine.update(settings.engineSettings(for: p))

        // Pointer speed for every connected mouse.
        var overrides: Set<String> = []
        for m in mice {
            if let v = p.pointerSpeed[m.key] {
                PointerControl.setSpeed(v, vendorID: m.interface.vendorID, productID: m.interface.productID)
                overrides.insert(m.key)
            } else if lastPointerOverrides.contains(m.key) {
                PointerControl.setSpeed(PointerControl.systemSpeed(), vendorID: m.interface.vendorID, productID: m.interface.productID)
            }
        }
        lastPointerOverrides = overrides
        if mouseKey.map(overrides.contains) == true || changed { loadPointer() }

        // DPI stage (live switch only; nothing is written to the mouse).
        if let stage = p.dpiStage, connection != nil, stage < savedStages.count,
           changed || lastAppliedStageProfile != p.id, liveStage != stage {
            switchLiveStage(stage)
        }
        lastAppliedStageProfile = p.id
    }

    func requestAccessibility() {
        InputEngine.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func saveSettings() {
        do { try settings.save() } catch { errorMessage = "Couldn't save settings: \(error)" }
    }
}
