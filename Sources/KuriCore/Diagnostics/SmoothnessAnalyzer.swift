import Foundation

/// Turns a list of mouse-report timestamps into numbers a person can act on:
/// real report rate, timing jitter, dropouts, and how evenly reports land on display frames.
/// Pure math, no I/O, so it is unit-tested.
public struct SmoothnessReport: Equatable, Sendable {
    public var samples: Int
    public var movingSeconds: Double
    /// Median-based rate: robust to the pauses between movements.
    public var reportRateHz: Double
    public var meanIntervalMs: Double
    public var jitterMs: Double
    public var p99IntervalMs: Double
    /// Intervals more than 1.75× the median while moving: a missing report shows up as a 2× gap.
    public var dropouts: Int
    public var dropoutPercent: Double
    public var displayHz: Double
    public var reportsPerFrame: Double
    /// Variation of reports-per-frame while moving (coefficient of variation, %). Lower is smoother.
    public var frameUnevennessPercent: Double

    public enum Verdict: String, Sendable {
        case smooth = "Smooth"
        case okay = "Okay"
        case choppy = "Choppy"
        case notEnoughData = "Not enough movement"
    }

    public var verdict: Verdict {
        if samples < 50 || movingSeconds < 0.5 { return .notEnoughData }
        if reportRateHz < displayHz * 2 || frameUnevennessPercent > 25 || dropoutPercent > 3 { return .choppy }
        if frameUnevennessPercent > 10 || dropoutPercent > 1 { return .okay }
        return .smooth
    }

    public var explanation: String {
        switch verdict {
        case .notEnoughData:
            return "Keep moving the mouse in circles for a few seconds."
        case .choppy where reportRateHz < displayHz * 2:
            return String(format: "The mouse reports about %.0f times per second, close to your screen's %.0f Hz, so frames get uneven amounts of movement on the desktop. A higher rate evens this out, but for League on Mac Riot recommends staying below 1000 Hz. Compare rates in game.", reportRateHz, displayHz)
        case .choppy where dropoutPercent > 3:
            return String(format: "%.1f%% of reports arrived late or went missing. That usually means radio interference or a busy USB hub. Move the receiver closer to the mouse, directly on the Mac.", dropoutPercent)
        case .choppy:
            return String(format: "Movement per frame varies by %.0f%%. Try a different report rate and test again.", frameUnevennessPercent)
        case .okay:
            return String(format: "Mostly smooth. Movement per frame varies by %.0f%%, with %.1f%% late reports.", frameUnevennessPercent, dropoutPercent)
        case .smooth:
            return String(format: "About %.0f reports per screen frame, arriving evenly. This is as smooth as your display can show.", reportsPerFrame)
        }
    }
}

public enum SmoothnessAnalyzer {
    /// A gap longer than this means the hand stopped; it's excluded from the stats.
    static let pauseThreshold = 0.05

    /// - Parameters:
    ///   - timestamps: report arrival times in seconds, ascending.
    ///   - displayHz: refresh rate of the screen the cursor is on.
    public static func analyze(timestamps: [Double], displayHz: Double) -> SmoothnessReport {
        let sorted = timestamps.sorted()
        let intervals = zip(sorted.dropFirst(), sorted).map { $0 - $1 }.filter { $0 > 0 && $0 < pauseThreshold }
        guard intervals.count >= 2 else {
            return SmoothnessReport(samples: sorted.count, movingSeconds: 0, reportRateHz: 0, meanIntervalMs: 0, jitterMs: 0, p99IntervalMs: 0,
                                    dropouts: 0, dropoutPercent: 0, displayHz: displayHz, reportsPerFrame: 0, frameUnevennessPercent: 0)
        }
        let ordered = intervals.sorted()
        let median = ordered[ordered.count / 2]
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        let variance = intervals.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(intervals.count)
        let p99 = ordered[min(ordered.count - 1, Int(Double(ordered.count) * 0.99))]
        let dropouts = intervals.filter { $0 > median * 1.75 }.count
        let moving = intervals.reduce(0, +)

        // Reports per display frame, only for frames fully inside a movement burst.
        let frame = 1.0 / displayHz
        var perFrame: [Int] = []
        for burst in bursts(sorted) where burst.count > 2 {
            let start = burst[0]
            let frames = Int((burst[burst.count - 1] - start) / frame)
            guard frames >= 2 else { continue }
            var counts = [Int](repeating: 0, count: frames)
            for t in burst {
                let f = Int((t - start) / frame)
                if f < frames { counts[f] += 1 }
            }
            perFrame += counts.dropFirst() // the first frame is partial
        }
        let pfMean = perFrame.isEmpty ? 0 : Double(perFrame.reduce(0, +)) / Double(perFrame.count)
        let pfVar = perFrame.isEmpty ? 0 : perFrame.reduce(0.0) { $0 + (Double($1) - pfMean) * (Double($1) - pfMean) } / Double(perFrame.count)
        let cv = pfMean > 0 ? (pfVar.squareRoot() / pfMean) * 100 : 0

        return SmoothnessReport(
            samples: sorted.count,
            movingSeconds: moving,
            reportRateHz: 1.0 / median,
            meanIntervalMs: mean * 1000,
            jitterMs: variance.squareRoot() * 1000,
            p99IntervalMs: p99 * 1000,
            dropouts: dropouts,
            dropoutPercent: Double(dropouts) / Double(intervals.count) * 100,
            displayHz: displayHz,
            reportsPerFrame: pfMean,
            frameUnevennessPercent: cv
        )
    }

    /// Split timestamps into continuous movement bursts.
    static func bursts(_ t: [Double]) -> [[Double]] {
        var result: [[Double]] = []
        var current: [Double] = []
        for x in t {
            if let last = current.last, x - last >= pauseThreshold {
                result.append(current)
                current = []
            }
            current.append(x)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
