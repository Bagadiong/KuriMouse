import AppKit
import SwiftUI

/// Alitara Solutions / KuriMouse visual identity. "Kuri" is Japanese for chestnut, so the accent is
/// a warm chestnut that holds up in light and dark mode.
enum Brand {
    static let company = "Alitara Solutions"
    static let product = "KuriMouse"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }

    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.95, green: 0.58, blue: 0.32, alpha: 1)
            : NSColor(srgbRed: 0.78, green: 0.40, blue: 0.16, alpha: 1)
    })
    static let accentDeep = Color(nsColor: NSColor(srgbRed: 0.55, green: 0.24, blue: 0.10, alpha: 1))

    static let heroGradient = LinearGradient(colors: [accent, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// The KuriMouse mark: a mouse glyph on the chestnut gradient tile.
struct BrandMark: View {
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Brand.heroGradient)
            Image(systemName: "computermouse.fill")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: Brand.accentDeep.opacity(0.35), radius: size * 0.12, y: size * 0.05)
    }
}

/// Small rounded label used for statuses ("Active", "Full control", …).
struct Pill: View {
    let text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(tint)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Big number with a caption, for dashboard stats.
struct StatTile: View {
    let value: String
    let label: String
    var systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage).font(.title3).foregroundStyle(Brand.accent)
            Text(value).font(.title2.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.15)))
    }
}
