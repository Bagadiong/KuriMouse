import Charts
import KuriCore
import SwiftUI

/// DPI stages as a line you can drag: grab a point and move it up or down.
struct DPIStagesChart: View {
    @Binding var stages: [Int]
    let defaultStage: Int
    let range: ClosedRange<Int>
    let snap: (Int) -> Int
    @State private var dragging: Int?

    var body: some View {
        Chart {
            ForEach(Array(stages.enumerated()), id: \.offset) { i, dpi in
                LineMark(x: .value("Stage", i + 1), y: .value("DPI", dpi))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Brand.accent.opacity(0.6))
                PointMark(x: .value("Stage", i + 1), y: .value("DPI", dpi))
                    .symbolSize(i == dragging ? 260 : (i == defaultStage ? 200 : 120))
                    .foregroundStyle(i == defaultStage ? Brand.accent : Color.secondary)
                    .annotation(position: .top, spacing: 6) {
                        Text("\(dpi)").font(.caption.monospacedDigit().bold())
                            .foregroundStyle(i == defaultStage ? Brand.accent : .primary)
                    }
            }
        }
        .chartXScale(domain: 0.6...(Double(stages.count) + 0.4))
        .chartXAxis {
            AxisMarks(values: Array(1...max(stages.count, 1))) { v in
                AxisValueLabel { Text("Stage \(v.as(Int.self) ?? 0)") }
            }
        }
        .chartYScale(domain: Double(range.lowerBound)...Double(range.upperBound), type: .log)
        .chartYAxis {
            AxisMarks(values: [100, 200, 400, 800, 1600, 3200, 6400, 12800, 25600, 44000].filter { range.contains($0) }) { v in
                AxisGridLine()
                AxisValueLabel { Text(formatDPI(v.as(Int.self) ?? 0)) }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { g in
                                guard let plot = proxy.plotFrame else { return }
                                let frame = geo[plot]
                                let p = CGPoint(x: g.location.x - frame.minX, y: g.location.y - frame.minY)
                                if dragging == nil, let x: Double = proxy.value(atX: g.startLocation.x - frame.minX) {
                                    dragging = min(max(Int(x.rounded()) - 1, 0), stages.count - 1)
                                }
                                guard let i = dragging, let y: Double = proxy.value(atY: p.y) else { return }
                                stages[i] = snap(min(max(Int(y), range.lowerBound), range.upperBound))
                            }
                            .onEnded { _ in dragging = nil }
                    )
            }
        }
        .frame(height: 220)
    }
}

/// Hand speed → cursor speed. Straight line when acceleration is off; macOS's own curve when on.
/// Drag up or down on the chart to change pointer speed.
struct ResponseCurveChart: View {
    let speed: Double
    let accelerationOn: Bool
    let curves: [AccelCurve]
    var onDrag: ((Double) -> Void)?
    @State private var dragStart: Double?

    static let maxHandSpeed = 12.0
    static let samples = stride(from: 0.0, through: maxHandSpeed, by: 0.25).map { $0 }

    /// Linear mode: macOS scales movement by the tracking speed. Shown relative to speed 1.
    func output(_ x: Double) -> Double {
        if accelerationOn { return AccelCurve.blended(curves, speed: speed)(x) }
        return x * max(speed, 0.02)
    }

    var yMax: Double {
        // Linear: fixed scale so dragging visibly tilts the line (speeds above 2 run off the top).
        let top = accelerationOn ? AccelCurve.blended(curves, speed: 3)(Self.maxHandSpeed) : Self.maxHandSpeed * 2
        return max(top, 1)
    }

    var body: some View {
        Chart {
            ForEach(Self.samples, id: \.self) { x in
                LineMark(x: .value("Hand speed", x), y: .value("Cursor", x), series: .value("Line", "1:1"))
                    .foregroundStyle(Color.secondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            ForEach(Self.samples, id: \.self) { x in
                LineMark(x: .value("Hand speed", x), y: .value("Cursor", min(output(x), yMax)), series: .value("Line", "You"))
                    .foregroundStyle(Brand.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.catmullRom)
            }
        }
        .chartXScale(domain: 0...Self.maxHandSpeed)
        .chartYScale(domain: 0...yMax)
        .chartXAxisLabel("How fast you move the mouse →")
        .chartYAxisLabel("How fast the cursor moves →")
        .chartXAxis { AxisMarks { _ in AxisGridLine() } }
        .chartYAxis { AxisMarks { _ in AxisGridLine() } }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { g in
                                guard let onDrag, let plot = proxy.plotFrame else { return }
                                if dragStart == nil { dragStart = speed }
                                let h = geo[plot].height
                                let next = (dragStart ?? speed) - Double(g.translation.height / max(h, 1)) * 3
                                onDrag(min(max(next, PointerControl.speedRange.lowerBound), PointerControl.speedRange.upperBound))
                            }
                            .onEnded { _ in dragStart = nil }
                    )
            }
        }
        .frame(height: 240)
    }
}

func formatDPI(_ v: Int) -> String { v >= 1000 && v % 1000 == 0 ? "\(v / 1000)K" : (v >= 1000 ? String(format: "%.1fK", Double(v) / 1000) : "\(v)") }
