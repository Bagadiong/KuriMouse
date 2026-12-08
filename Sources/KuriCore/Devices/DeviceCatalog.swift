import Foundation

/// A mouse brand and the software its maker recommends.
public struct MouseBrand: Equatable, Sendable, Identifiable {
    public enum MacSupport: String, Sendable {
        case macApp          // official app runs on macOS
        case macPreview      // official Mac app exists but is a preview / limited
        case windowsOnly     // official app is Windows-only
        case noSoftware      // settings live on the mouse itself; no app needed
        case builtIn         // configured in System Settings
        case unknown         // not verified; check the maker's site

        public var label: String {
            switch self {
            case .macApp: "Mac app available"
            case .macPreview: "Mac app in preview"
            case .windowsOnly: "Windows only"
            case .noSoftware: "No app needed"
            case .builtIn: "Built into macOS"
            case .unknown: "Check the maker's site"
            }
        }
    }

    public var id: String { name }
    public let name: String
    public let vendorIDs: Set<Int>
    /// Lower-case words that identify the brand in a product or manufacturer name.
    public let keywords: [String]
    public let appName: String?
    public let appURL: URL?
    public let macSupport: MacSupport
    public let isGamingBrand: Bool
    public let note: String?
}

/// Known mouse makers. Vendor IDs are USB-IF assigned IDs; brands sharing a generic chipset
/// vendor are matched by name instead.
public enum DeviceCatalog {
    public static let brands: [MouseBrand] = [
        MouseBrand(name: "Logitech", vendorIDs: [0x046D], keywords: ["logitech", "logi "],
                   appName: "Logitech G HUB (gaming) / Logi Options+ (MX, POP)", appURL: URL(string: "https://www.logitechg.com/innovation/g-hub.html"),
                   macSupport: .macApp, isGamingBrand: true, note: "KuriMouse controls report rate, DPI and battery directly, without G HUB."),
        MouseBrand(name: "Razer", vendorIDs: [0x1532], keywords: ["razer"],
                   appName: "Razer Synapse for Mac", appURL: URL(string: "https://www.razer.com/synapse-4-mac"),
                   macSupport: .macPreview, isGamingBrand: true, note: "The Mac version needs Apple silicon and macOS 15 or later."),
        MouseBrand(name: "SteelSeries", vendorIDs: [0x1038], keywords: ["steelseries"],
                   appName: "SteelSeries GG", appURL: URL(string: "https://steelseries.com/gg"),
                   macSupport: .macApp, isGamingBrand: true, note: nil),
        MouseBrand(name: "Corsair", vendorIDs: [0x1B1C], keywords: ["corsair"],
                   appName: "Corsair iCUE", appURL: URL(string: "https://www.corsair.com/icue"),
                   macSupport: .macApp, isGamingBrand: true, note: "iCUE for macOS supports fewer devices than the Windows version."),
        MouseBrand(name: "HyperX", vendorIDs: [0x0951, 0x03F0], keywords: ["hyperx"],
                   appName: "HyperX NGENUITY", appURL: URL(string: "https://hyperx.com/pages/ngenuity"),
                   macSupport: .windowsOnly, isGamingBrand: true, note: nil),
        MouseBrand(name: "ROCCAT", vendorIDs: [0x1E7D], keywords: ["roccat"],
                   appName: "ROCCAT Swarm II", appURL: URL(string: "https://www.turtlebeach.com"),
                   macSupport: .windowsOnly, isGamingBrand: true, note: nil),
        MouseBrand(name: "ASUS ROG", vendorIDs: [0x0B05], keywords: ["asus", "rog "],
                   appName: "Armoury Crate", appURL: URL(string: "https://rog.asus.com/armoury-crate/"),
                   macSupport: .windowsOnly, isGamingBrand: true, note: nil),
        MouseBrand(name: "MSI", vendorIDs: [0x1462], keywords: ["msi "],
                   appName: "MSI Center", appURL: URL(string: "https://www.msi.com"),
                   macSupport: .windowsOnly, isGamingBrand: true, note: nil),
        MouseBrand(name: "Cooler Master", vendorIDs: [0x2516], keywords: ["cooler master", "coolermaster"],
                   appName: "MasterPlus+", appURL: URL(string: "https://www.coolermaster.com"),
                   macSupport: .windowsOnly, isGamingBrand: true, note: nil),
        MouseBrand(name: "BenQ ZOWIE", vendorIDs: [], keywords: ["zowie"],
                   appName: nil, appURL: URL(string: "https://zowie.benq.com"),
                   macSupport: .noSoftware, isGamingBrand: true, note: "ZOWIE mice are driverless: DPI and report rate are set with buttons on the mouse."),
        MouseBrand(name: "Glorious", vendorIDs: [], keywords: ["glorious"],
                   appName: "Glorious CORE", appURL: URL(string: "https://www.gloriousgaming.com"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "Pulsar", vendorIDs: [], keywords: ["pulsar"],
                   appName: "Pulsar Fusion", appURL: URL(string: "https://www.pulsar.gg"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "Lamzu", vendorIDs: [], keywords: ["lamzu"],
                   appName: "Lamzu software", appURL: URL(string: "https://www.lamzu.com"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "Finalmouse", vendorIDs: [], keywords: ["finalmouse"],
                   appName: "Finalmouse software", appURL: URL(string: "https://finalmouse.com"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "VAXEE", vendorIDs: [], keywords: ["vaxee"],
                   appName: nil, appURL: URL(string: "https://vaxee.co"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "Endgame Gear", vendorIDs: [], keywords: ["endgame"],
                   appName: "Endgame Gear software", appURL: URL(string: "https://www.endgamegear.com"),
                   macSupport: .unknown, isGamingBrand: true, note: nil),
        MouseBrand(name: "Microsoft", vendorIDs: [0x045E], keywords: ["microsoft"],
                   appName: "Mouse and Keyboard Center", appURL: URL(string: "https://www.microsoft.com/hardware"),
                   macSupport: .windowsOnly, isGamingBrand: false, note: nil),
        MouseBrand(name: "Apple", vendorIDs: [0x05AC, 0x004C], keywords: ["magic mouse", "apple"],
                   appName: "System Settings → Mouse", appURL: nil,
                   macSupport: .builtIn, isGamingBrand: false, note: nil),
    ]

    /// Identify a brand from USB/Bluetooth vendor ID first, then from product/manufacturer names.
    public static func brand(vendorID: Int, product: String, manufacturer: String) -> MouseBrand? {
        let text = (product + " " + manufacturer + " ").lowercased()
        // Name first for brands that share generic chipset vendor IDs.
        if let byName = brands.first(where: { b in b.vendorIDs.isEmpty && b.keywords.contains { text.contains($0) } }) {
            return byName
        }
        if let byVendor = brands.first(where: { $0.vendorIDs.contains(vendorID) }) { return byVendor }
        return brands.first { b in b.keywords.contains { text.contains($0) } }
    }
}

/// A connected mouse, from any maker, as KuriMouse sees it.
public struct ConnectedMouse: Identifiable, Hashable, Sendable {
    public enum Support: String, Sendable {
        case full      // KuriMouse also controls the mouse's hardware (Logitech HID++)
        case standard  // pointer, scrolling, buttons, gestures and profiles (any mouse)
    }

    public var id: String { key }
    /// Stable key for settings: "vvvv:pppp" USB/Bluetooth ID.
    public let key: String
    public let interface: HIDDeviceInfo
    public let name: String
    public let brand: MouseBrand?
    public let connection: String
    public var support: Support

    public init(key: String, interface: HIDDeviceInfo, name: String, brand: MouseBrand?, connection: String, support: Support) {
        self.key = key
        self.interface = interface
        self.name = name
        self.brand = brand
        self.connection = connection
        self.support = support
    }

    public static func == (a: ConnectedMouse, b: ConnectedMouse) -> Bool { a.key == b.key && a.support == b.support && a.name == b.name }
    public func hash(into h: inout Hasher) { h.combine(key) }
}

public enum MouseScanner {
    /// Every external mouse macOS currently sees, one entry per device (receivers and
    /// multi-interface mice collapse to one). The built-in trackpad is left out.
    public static func connectedMice(hidppLocations: Set<Int> = []) -> [ConnectedMouse] {
        var seen = Set<String>()
        return HIDRegistry.allDevices()
            .filter { $0.isMouse && !isBuiltIn($0) }
            .sorted { ($0.transport, $0.locationID) < ($1.transport, $1.locationID) }
            .compactMap { d -> ConnectedMouse? in
                let key = d.usbID
                guard seen.insert(key + "@\(d.locationID)").inserted else { return nil }
                let brand = DeviceCatalog.brand(vendorID: d.vendorID, product: d.product, manufacturer: d.manufacturer)
                return ConnectedMouse(
                    key: key,
                    interface: d,
                    name: d.product.isEmpty ? "\(brand?.name ?? "Unknown") mouse" : d.product,
                    brand: brand,
                    connection: connectionLabel(d),
                    support: hidppLocations.contains(d.locationID) && d.isLogitech ? .full : .standard
                )
            }
    }

    static func isBuiltIn(_ d: HIDDeviceInfo) -> Bool {
        let t = d.transport.uppercased()
        return t == "FIFO" || t == "SPI" || t == "I2C" || d.product.localizedCaseInsensitiveContains("Apple Internal")
            || d.product.localizedCaseInsensitiveContains("trackpad")
    }

    static func connectionLabel(_ d: HIDDeviceInfo) -> String {
        let t = d.transport.lowercased()
        if t.contains("bluetooth") { return "Bluetooth" }
        if d.product.localizedCaseInsensitiveContains("receiver") { return "USB receiver" }
        if t.contains("usb") { return "USB" }
        return d.transport.isEmpty ? "Unknown" : d.transport
    }
}
