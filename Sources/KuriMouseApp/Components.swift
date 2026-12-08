import KuriCore
import SwiftUI

struct Card<Content: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let systemImage { Label(title, systemImage: systemImage).font(.title3.bold()) } else { Text(title).font(.title3.bold()) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.15)))
    }
}

struct Notice: View {
    enum Kind { case success, error, info }
    let text: String
    let kind: Kind

    var body: some View {
        Label(text, systemImage: icon)
            .font(.callout)
            .foregroundStyle(color)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            .textSelection(.enabled)
    }

    private var icon: String {
        switch kind {
        case .success: "checkmark.seal.fill"
        case .error: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .success: .green
        case .error: .red
        case .info: .blue
        }
    }
}

/// A slider that can only land on the given values (e.g. report rates), with labelled ticks.
struct StepSlider: View {
    let values: [Int]
    @Binding var value: Int
    var label: (Int) -> String
    var tint: Color = .accentColor

    private var index: Binding<Double> {
        Binding(
            get: { Double(values.firstIndex(of: value) ?? values.indices.min(by: { abs(values[$0] - value) < abs(values[$1] - value) }) ?? 0) },
            set: { value = values[min(max(Int($0.rounded()), 0), values.count - 1)] }
        )
    }

    var body: some View {
        VStack(spacing: 2) {
            Slider(value: index, in: 0...Double(max(values.count - 1, 1)), step: 1)
                .tint(tint)
            HStack {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    Text(label(v))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(v == value ? .primary : .secondary)
                        .fontWeight(v == value ? .bold : .regular)
                    if i < values.count - 1 { Spacer(minLength: 0) }
                }
            }
        }
    }
}

/// A slider on a logarithmic scale (good for DPI and speed multipliers), snapping through `snap`.
struct LogSlider: View {
    let range: ClosedRange<Double>
    @Binding var value: Double
    var snap: (Double) -> Double = { $0 }

    private var position: Binding<Double> {
        Binding(
            get: { (log(value) - log(range.lowerBound)) / (log(range.upperBound) - log(range.lowerBound)) },
            set: { p in value = snap(exp(log(range.lowerBound) + p * (log(range.upperBound) - log(range.lowerBound)))) }
        )
    }

    var body: some View {
        Slider(value: position, in: 0...1)
    }
}

struct PermissionBanner: View {
    let model: MouseModel

    var body: some View {
        if model.engineStatus == .needsPermission {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Allow KuriMouse to adjust scrolling and buttons").font(.headline)
                    Text("macOS asks for the Accessibility permission before any app can change what mouse buttons and the wheel do. KuriMouse only changes the wheel and button events you set here; it never moves your pointer, and it steps aside in games.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Open Accessibility Settings…") { model.requestAccessibility() }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct EngineStatusLine: View {
    let status: InputEngine.Status

    var body: some View {
        Label(text, systemImage: icon).font(.callout).foregroundStyle(color)
    }

    private var text: String {
        switch status {
        case .off: "Using macOS defaults (nothing to change)"
        case .needsPermission: "Waiting for Accessibility permission"
        case .active: "Active"
        case let .pausedForGame(name): "Paused while \(name) is in front (Game Mode)"
        }
    }

    private var icon: String {
        switch status {
        case .off: "circle"
        case .needsPermission: "exclamationmark.triangle.fill"
        case .active: "checkmark.circle.fill"
        case .pausedForGame: "gamecontroller.fill"
        }
    }

    private var color: Color {
        switch status {
        case .off: .secondary
        case .needsPermission: .orange
        case .active: .green
        case .pausedForGame: .purple
        }
    }
}

func formatRate(_ hz: Int) -> String { hz >= 1000 ? "\(hz / 1000)K" : "\(hz)" }
