import AppKit
import CoreGraphics
import Foundation
import IOKit

/// Read-only checks for things on the Mac that cause mouse stutter or interfere with games.
public struct SystemCheck: Identifiable, Sendable {
    public enum Status: Sendable {
        case ok, warning, info
        public var symbol: String {
            switch self {
            case .ok: "ok"
            case .warning: "!!"
            case .info: "i"
            }
        }
    }

    public var id: String
    public var title: String
    public var status: Status
    public var detail: String
    public var fix: String?
}

public enum SystemChecks {
    public static func runAll() -> [SystemCheck] {
        receiverPlacement() + displays() + [hotCorners(), lowPowerMode(), shakeToLocate(), pointerAcceleration(), conflictingApps()]
    }

    // MARK: USB receiver placement

    struct USBNode {
        let id: UInt64
        let name: String
        let vendorID: Int
        let productID: Int
        let isHub: Bool
        let hubChain: [UInt64] // registry IDs of hub ancestors, nearest first
        let speed: Int
    }

    static func usbDevices() -> [USBNode] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var nodes: [USBNode] = []
        while case let s = IOIteratorNext(iterator), s != 0 {
            defer { IOObjectRelease(s) }
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(s, &id)
            var chain: [UInt64] = []
            var current = s
            IOObjectRetain(current)
            while true {
                var parent: io_registry_entry_t = 0
                let kr = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
                IOObjectRelease(current)
                guard kr == KERN_SUCCESS, parent != 0 else { break }
                if IOObjectConformsTo(parent, "IOUSBHostDevice") != 0 {
                    var pid: UInt64 = 0
                    IORegistryEntryGetRegistryEntryID(parent, &pid)
                    chain.append(pid)
                }
                current = parent
            }
            let name = (prop("USB Product Name") as? String) ?? (prop("kUSBProductString") as? String) ?? "USB device"
            nodes.append(USBNode(
                id: id,
                name: name,
                vendorID: (prop("idVendor") as? NSNumber)?.intValue ?? 0,
                productID: (prop("idProduct") as? NSNumber)?.intValue ?? 0,
                isHub: (prop("bDeviceClass") as? NSNumber)?.intValue == 9,
                hubChain: chain,
                speed: (prop("Device Speed") as? NSNumber)?.intValue ?? -1
            ))
        }
        return nodes
    }

    public static func receiverPlacement() -> [SystemCheck] {
        let all = usbDevices()
        let receivers = all.filter { $0.vendorID == 0x046D && LogitechDiscovery.receiverPIDs.contains($0.productID) }
        if receivers.isEmpty {
            return [SystemCheck(id: "receiver", title: "Wireless receiver", status: .info,
                                detail: "No Logitech USB receiver found (mouse may be wired or Bluetooth).", fix: nil)]
        }
        return receivers.map { r in
            let hubs = r.hubChain.count
            if hubs == 0 {
                return SystemCheck(id: "receiver-\(r.id)", title: "Wireless receiver", status: .ok,
                                   detail: "\(r.name) is plugged directly into the Mac.", fix: nil)
            }
            let siblings = all.filter { !$0.isHub && $0.id != r.id && $0.hubChain.first == r.hubChain.first }.map(\.name)
            let busy = siblings.filter { n in ["webcam", "camera", "audio", "headset", "microphone", "dac"].contains { n.localizedCaseInsensitiveContains($0) } }
            var detail = "\(r.name) is behind \(hubs) USB hub\(hubs == 1 ? "" : "s")"
            if !siblings.isEmpty { detail += ", sharing it with: \(siblings.joined(separator: ", "))" }
            detail += "."
            if !busy.isEmpty { detail += " Streaming devices (\(busy.joined(separator: ", "))) on the same hub make dropped or late mouse reports more likely." }
            return SystemCheck(id: "receiver-\(r.id)", title: "Wireless receiver", status: .warning, detail: detail,
                               fix: "Plug the receiver straight into the Mac, or use the mouse's extension cable so the receiver sits on the desk near the mouse, away from hubs and docks.")
        }
    }

    // MARK: Displays

    public static func displays() -> [SystemCheck] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.compactMap { id in
            guard let mode = CGDisplayCopyDisplayMode(id) else { return nil }
            let name = displayName(id)
            let current = mode.refreshRate
            let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
            let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
            let sameSize = modes.filter { $0.pixelWidth == mode.pixelWidth && $0.pixelHeight == mode.pixelHeight }
            let best = sameSize.map(\.refreshRate).max() ?? current
            let bestAny = modes.map(\.refreshRate).max() ?? current
            let cur = Int(current.rounded())
            if best > current + 1 {
                return SystemCheck(id: "display-\(id)", title: "Display: \(name)", status: .warning,
                                   detail: "Running at \(cur) Hz, but this display offers up to \(Int(best.rounded())) Hz at this resolution.",
                                   fix: "System Settings → Displays → \(name) → Refresh rate → \(Int(best.rounded())) Hz.")
            }
            var detail = "Running at \(cur) Hz (\(mode.pixelWidth)×\(mode.pixelHeight)), the highest it offers at this resolution."
            if bestAny > current + 1 {
                detail += " Up to \(Int(bestAny.rounded())) Hz is available at a different resolution."
            }
            return SystemCheck(id: "display-\(id)", title: "Display: \(name)", status: cur >= 120 ? .ok : .info, detail: detail,
                               fix: cur < 120 ? "If this monitor is rated above \(cur) Hz, the cable, adapter or dock may be limiting it. Try a direct USB-C/DisplayPort or HDMI 2.0+ cable." : nil)
        }
    }

    static func displayName(_ id: CGDirectDisplayID) -> String {
        MainActor.assumeIsolated {
            NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?.localizedName
        } ?? (CGDisplayIsBuiltin(id) != 0 ? "Built-in display" : "Display \(id)")
    }

    // MARK: macOS settings Riot flags for League

    static let hotCornerActions: [Int: String] = [
        2: "Mission Control", 3: "Application Windows", 4: "Desktop", 5: "Start Screen Saver", 6: "Disable Screen Saver",
        7: "Dashboard", 10: "Put Display to Sleep", 11: "Launchpad", 12: "Notification Center", 13: "Lock Screen", 14: "Quick Note",
    ]

    public static func hotCorners() -> SystemCheck {
        let corners = [("tl", "top-left"), ("tr", "top-right"), ("bl", "bottom-left"), ("br", "bottom-right")]
        let active: [String] = corners.compactMap { key, label in
            let v = (CFPreferencesCopyAppValue("wvous-\(key)-corner" as CFString, "com.apple.dock" as CFString) as? NSNumber)?.intValue ?? 0
            guard v > 1 else { return nil }
            return "\(label) = \(hotCornerActions[v] ?? "action \(v)")"
        }
        if active.isEmpty {
            return SystemCheck(id: "hotcorners", title: "Hot Corners", status: .ok, detail: "None set.", fix: nil)
        }
        return SystemCheck(id: "hotcorners", title: "Hot Corners", status: .warning,
                           detail: "Active: \(active.joined(separator: ", ")). Riot recommends turning these off for League; moving the cursor into a corner mid-fight triggers them.",
                           fix: "System Settings → Desktop & Dock → Hot Corners… → set each to “–” (or hold a modifier key).")
    }

    public static func lowPowerMode() -> SystemCheck {
        let on = ProcessInfo.processInfo.isLowPowerModeEnabled
        return SystemCheck(id: "lowpower", title: "Low Power Mode", status: on ? .warning : .ok,
                           detail: on ? "On. This slows the Mac down in games." : "Off.",
                           fix: on ? "System Settings → Battery → Low Power Mode → Never (Riot recommends this for League)." : nil)
    }

    static func globalPref(_ key: String) -> Any? {
        CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    public static func shakeToLocate() -> SystemCheck {
        let disabled = (globalPref("CGDisableCursorLocationMagnification") as? NSNumber)?.boolValue ?? false
        return SystemCheck(id: "shake", title: "Shake pointer to locate", status: disabled ? .ok : .warning,
                           detail: disabled ? "Off." : "On. Riot says it can make League drop performance or pause during fast mouse movement.",
                           fix: disabled ? nil : "System Settings → Accessibility → Display → Pointer → turn off “Shake mouse pointer to locate”.")
    }

    public static func pointerAcceleration() -> SystemCheck {
        let linear = (globalPref("com.apple.mouse.linear") as? NSNumber)?.boolValue ?? false
        return SystemCheck(id: "accel", title: "Pointer acceleration", status: linear ? .ok : .info,
                           detail: linear ? "Off: the same hand movement always moves the cursor the same distance." : "On: fast movements travel further than slow ones, which makes aiming less consistent.",
                           fix: linear ? nil : "System Settings → Mouse → Advanced… → turn off Pointer acceleration.")
    }

    /// Mouse utilities that rewrite input. Display name → prefixes of app names, bundle IDs,
    /// or launch-agent labels that belong to it.
    static let mouseUtilities: [(name: String, prefixes: [String])] = [
        ("Logitech G HUB", ["G HUB", "lghub", "com.logi.ghub"]),
        ("Logi Options+", ["Logi Options", "logioptionsplus", "com.logi.optionsplus", "com.logi.cp-dev-mgr"]),
        ("SteerMouse", ["SteerMouse", "jp.plentycom.app.SteerMouse", "jp.plentycom.boa.SteerMouse"]),
        ("BetterMouse", ["BetterMouse", "com.naotanhaocan.BetterMouse"]),
        ("Mac Mouse Fix", ["Mac Mouse Fix", "com.nuebling.mac-mouse-fix"]),
        ("LinearMouse", ["LinearMouse", "com.lujjjh.LinearMouse"]),
        ("Razer Synapse", ["Razer Synapse", "com.razer"]),
        ("USB Overdrive", ["USB Overdrive", "com.usboverdrive"]),
    ]

    /// Which mouse utility a process name, bundle ID or launch-agent label belongs to, if any.
    public static func mouseUtility(matching names: [String]) -> String? {
        mouseUtilities.first { _, prefixes in
            names.contains { n in prefixes.contains { n.lowercased().hasPrefix($0.lowercased()) } }
        }?.name
    }

    public static func conflictingApps() -> SystemCheck {
        // Running utilities, split into installed ones and helpers whose app was deleted
        // (the process keeps running from its old location until it is quit or the Mac restarts).
        let running: [(name: String, leftover: Bool)] = MainActor.assumeIsolated {
            NSWorkspace.shared.runningApplications.compactMap { app in
                guard let name = mouseUtility(matching: [app.localizedName, app.bundleIdentifier].compactMap { $0 }) else { return nil }
                let path = app.bundleURL?.path(percentEncoded: false) ?? ""
                let leftover = path.isEmpty || path.contains("/.Trash/") || !FileManager.default.fileExists(atPath: path)
                return (name, leftover)
            }
        }
        let active = Set(running.filter { !$0.leftover }.map(\.name)).sorted()
        let orphans = Set(running.filter(\.leftover).map(\.name)).sorted()
        let staleAgents = staleLaunchAgents()

        var problems: [String] = []
        var fixes: [String] = []
        if !active.isEmpty {
            problems.append("Running: \(active.joined(separator: ", ")). Mouse apps that rewrite input add their own processing delay, and two of them can fight over the same settings.")
            fixes.append("Quit \(active.joined(separator: " and ")) before playing, and while testing KuriMouse.")
        }
        if !orphans.isEmpty {
            problems.append("A background helper from \(orphans.joined(separator: ", ")) is still running even though the app was deleted. It keeps processing mouse input until it is stopped.")
            fixes.append("Restart the Mac, or quit the helper in Activity Monitor.")
        }
        if !staleAgents.isEmpty {
            problems.append("Leftover login item\(staleAgents.count == 1 ? "" : "s") from a deleted app: \(staleAgents.map(\.lastPathComponent).joined(separator: ", ")).")
            fixes.append("Move \(staleAgents.count == 1 ? "it" : "them") to the Trash from \(Set(staleAgents.map { $0.deletingLastPathComponent().path(percentEncoded: false) }).sorted().joined(separator: " and ")).")
        }
        if problems.isEmpty {
            return SystemCheck(id: "conflicts", title: "Other mouse software", status: .ok, detail: "None running.", fix: nil)
        }
        return SystemCheck(id: "conflicts", title: "Other mouse software", status: .warning,
                           detail: problems.joined(separator: " "), fix: fixes.joined(separator: " "))
    }

    /// Launch agents of known mouse utilities whose program no longer exists.
    static func staleLaunchAgents() -> [URL] {
        let dirs = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
                    URL(fileURLWithPath: "/Library/LaunchAgents")]
        return dirs.flatMap { dir -> [URL] in
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            return files.filter { url in
                guard url.pathExtension == "plist",
                      let plist = NSDictionary(contentsOf: url),
                      mouseUtility(matching: [(plist["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent]) != nil
                else { return false }
                let program = (plist["Program"] as? String) ?? (plist["ProgramArguments"] as? [String])?.first
                guard let program else { return false }
                return !FileManager.default.fileExists(atPath: program)
            }
        }
    }
}
