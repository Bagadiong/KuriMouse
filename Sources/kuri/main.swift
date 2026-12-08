import Foundation
import KuriCore

// Development probe for KuriMouse.
//   kuri list                 every HID interface macOS sees (mice and Logitech ones highlighted)
//   kuri info                 talk HID++ to each Logitech mouse: name, battery, DPI, report rate, features
//   kuri raw <feat> <fn> [b]  call any HID++ function on the first device (hex), print the raw reply
//   kuri dpi <value>          set DPI on the first device
//   kuri rate <hz>            set report rate on the first device
//   kuri checks               system checks that affect smoothness (USB hub, display, Hot Corners, ...)

let args = Array(CommandLine.arguments.dropFirst())
let command = args.first ?? "info"

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }

func firstDevice() -> LogitechConnection {
    guard let c = LogitechDiscovery.discover().first else {
        print("No Logitech HID++ device answered.")
        exit(1)
    }
    return c
}

switch command {
case "list":
    for d in HIDRegistry.allDevices().sorted(by: { ($0.locationID, $0.primaryUsagePage) < ($1.locationID, $1.primaryUsagePage) }) {
        let tag = d.isHIDPPInterface ? "  <- HID++" : d.isMouse ? "  <- mouse" : ""
        print(String(format: "%@  %-28@ %-10@ page 0x%04X usage 0x%02X  loc 0x%08X  reports %@%@",
                     d.usbID, d.product as NSString, d.transport as NSString, d.primaryUsagePage, d.primaryUsage, d.locationID,
                     d.reportIDs.sorted().map { String(format: "%02X", $0) }.joined(separator: ","), tag))
    }

case "info":
    let conns = LogitechDiscovery.discover { print("  · \($0)") }
    if conns.isEmpty { print("No Logitech HID++ device answered."); exit(1) }
    for c in conns {
        let d = c.device
        print("\n=== \((try? d.name()) ?? "Unknown device") ===")
        print("Interface: \(c.interface.product) [\(c.interface.usbID)] via \(c.viaReceiver ? "receiver slot \(d.deviceIndex)" : "direct connection")")
        print("HID++ \(c.protocolMajor).\(c.protocolMinor)")
        if let fw = try? d.firmwareVersions() { fw.forEach { print("Firmware: \($0)") } }
        do { print("Battery: \(try d.battery()?.label ?? "not reported")") } catch { print("Battery: \(error)") }
        do {
            if let dpi = try d.dpiInfo() {
                print("DPI: \(dpi.current) (default \(dpi.defaultDPI.map(String.init) ?? "-"); supported \(dpi.supported.label))")
            } else { print("DPI: not adjustable via 0x2201") }
        } catch { print("DPI: \(error)") }
        do {
            if let rr = try d.reportRateInfo() {
                let onboard = (try? d.onboardMode()) == .onboard
                let label = onboard ? "Host-mode report rate (unused while onboard memory is active)" : "Report rate"
                print("\(label): \(rr.currentHz) Hz (supported \(rr.supportedHz.map { "\($0)" }.joined(separator: ", ")) Hz)")
            } else { print("Report rate: not adjustable") }
        } catch { print("Report rate: \(error)") }
        do { print("Onboard profiles: \(try d.onboardMode()?.label ?? "not supported")") } catch { print("Onboard profiles: \(error)") }
        do {
            if let (sector, p, desc) = try d.activeOnboardProfile() {
                print("Active profile: sector \(sector), format \(desc.profileFormat), \(desc.profileCount) slots, sector size \(desc.sectorSize)")
                print("  report rate: \(p.reportRateHz.map { "\($0) Hz" } ?? "index \(p.reportRateIndex)")")
                print("  DPI stages: \(p.dpiStages.map { "\($0.x)" }.joined(separator: " / ")) (default stage \(p.defaultDPIIndex + 1))")
                print("  checksum: \(p.crcIsValid ? "valid" : "MISMATCH") (stored \(String(format: "%04X", p.storedCRC)), computed \(String(format: "%04X", p.computedCRC)))")
            }
        } catch { print("Active profile: \(error)") }
        do {
            print("Features:")
            for f in try d.featureTable() {
                print(String(format: "  [%2d] 0x%04X v%d %@%@", f.index, f.id, f.version, f.name, f.isHidden ? " (hidden)" : ""))
            }
        } catch { print("Feature table: \(error)") }
    }

case "raw":
    guard args.count >= 3, let feat = UInt16(args[1], radix: 16), let fn = UInt8(args[2], radix: 16) else {
        print("usage: kuri raw <featureID hex> <function hex> [param bytes hex...]"); exit(2)
    }
    let params = args.dropFirst(3).compactMap { UInt8($0, radix: 16) }
    let c = firstDevice()
    do { print(hex(try c.device.call(feat, function: fn, params))) } catch { print("error: \(error)"); exit(1) }

case "dpi":
    guard args.count >= 2, let v = Int(args[1]) else { print("usage: kuri dpi <value>"); exit(2) }
    let c = firstDevice()
    do { try c.device.setDPI(v); print("DPI now \(try c.device.dpiInfo()?.current ?? -1)") } catch { print("error: \(error)"); exit(1) }

case "rate":
    guard args.count >= 2, let v = Int(args[1]) else { print("usage: kuri rate <hz>"); exit(2) }
    let c = firstDevice()
    do {
        if try c.device.onboardMode() == .onboard {
            // Onboard memory decides the rate; the host-mode setting would be ignored.
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("KuriMouse/Backups/\((try? c.device.name()) ?? "mouse")")
            let backup = try c.device.setOnboardReportRate(hz: v, backupDirectory: dir)
            print("Saved in the mouse: \(try c.device.activeOnboardProfile()?.profile.reportRateHz ?? -1) Hz (backup \(backup.lastPathComponent))")
        } else {
            try c.device.setReportRate(hz: v)
            print("Report rate now \(try c.device.reportRateInfo()?.currentHz ?? -1) Hz")
        }
    } catch { print("error: \(error)"); exit(1) }

case "stages":
    // kuri stages 800,1200,1600,2400,3200 [startStage 1-based]
    guard args.count >= 2 else { print("usage: kuri stages <dpi,dpi,...> [start stage]"); exit(2) }
    let values = args[1].split(separator: ",").compactMap { Int($0) }
    let start = args.count >= 3 ? Int(args[2]).map { $0 - 1 } : nil
    let c = firstDevice()
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("KuriMouse/Backups/\((try? c.device.name()) ?? "mouse")")
    do {
        let backup = try c.device.applyOnboardChanges(.init(dpiStages: values, defaultDPIIndex: start), backupDirectory: dir)
        print("Saved. Backup: \(backup.lastPathComponent)")
        print("Live DPI now: \(try c.device.liveDPI() ?? -1), stage \(try c.device.currentDPIStage() + 1)")
    } catch { print("error: \(error)"); exit(1) }

case "pointer":
    let mouse = HIDRegistry.allDevices().first { $0.isMouse && $0.isLogitech }
    guard let m = mouse else { print("no Logitech mouse"); exit(1) }
    print("Mouse speed: \(PointerControl.speed(vendorID: m.vendorID, productID: m.productID).map { String(format: "%.3f", $0) } ?? "-") (system \(String(format: "%.3f", PointerControl.systemSpeed())))")
    print("Acceleration: \(PointerControl.accelerationEnabled ? "on" : "off")")
    let curves = PointerControl.accelerationCurves(hidRegistryID: m.registryID)
    print("Curves: \(curves.count)")
    for c in curves { print(String(format: "  idx %.3f  lin %.3f par %.3f cub %.3f  tL %.2f tR %.2f   out(4)=%.2f out(12)=%.2f", c.index, c.gainLinear, c.gainParabolic, c.gainCubic, c.tangentSpeedLinear, c.tangentSpeedParabolicRoot, c.output(4), c.output(12))) }

case "mice":
    for m in MouseScanner.connectedMice() {
        print("\(m.name) [\(m.key)] via \(m.connection) — brand: \(m.brand?.name ?? "unknown"), app: \(m.brand?.appName ?? "-") (\(m.brand?.macSupport.label ?? "-"))")
    }

case "checks":
    for check in SystemChecks.runAll() {
        print("[\(check.status.symbol)] \(check.title): \(check.detail)")
        if let fix = check.fix { print("      fix: \(fix)") }
    }

default:
    print("unknown command \(command)")
    exit(2)
}
