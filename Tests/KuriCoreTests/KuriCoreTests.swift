import Foundation
import Testing
@testable import KuriCore

@Suite("HID++ messages")
struct HIDPPMessageTests {
    @Test func encodesShortReportPaddedToSevenBytes() {
        let m = HIDPPMessage(reportID: .short, deviceIndex: 1, featureIndex: 0, function: 1, softwareID: 0xB, parameters: [0, 0, 0x5A])
        #expect(m.encoded() == [0x10, 0x01, 0x00, 0x1B, 0x00, 0x00, 0x5A])
    }

    @Test func encodesLongReportPaddedToTwentyBytes() {
        let m = HIDPPMessage(reportID: .long, deviceIndex: 1, featureIndex: 9, function: 2, softwareID: 0xB, parameters: [0, 0, 1])
        let bytes = m.encoded()
        #expect(bytes.count == 20)
        #expect(Array(bytes.prefix(7)) == [0x11, 0x01, 0x09, 0x2B, 0x00, 0x00, 0x01])
    }

    @Test func decodesAndMatchesReply() throws {
        let req = HIDPPMessage(reportID: .short, deviceIndex: 1, featureIndex: 0, function: 1, softwareID: 0xB, parameters: [0, 0, 0x5A])
        let reply = try #require(HIDPPMessage.decode([0x11, 0x01, 0x00, 0x1B, 0x04, 0x02, 0x5A] + Array(repeating: 0, count: 13)))
        #expect(reply.answers(req))
        #expect(reply.errorCode == nil)
        #expect(Array(reply.parameters.prefix(3)) == [4, 2, 0x5A])
    }

    @Test func recognisesHIDPP20Error() throws {
        let req = HIDPPMessage(reportID: .long, deviceIndex: 1, featureIndex: 9, function: 6, softwareID: 0xB, parameters: [0, 0, 0])
        let err = try #require(HIDPPMessage.decode([0x11, 0x01, 0xFF, 0x09, 0x6B, 0x05] + Array(repeating: 0, count: 14)))
        #expect(err.answers(req))
        #expect(err.errorCode == 0x05)
    }

    @Test func recognisesHIDPP10ErrorFromReceiver() throws {
        let req = HIDPPMessage(reportID: .short, deviceIndex: 3, featureIndex: 0, function: 1, softwareID: 0xB, parameters: [0, 0, 0x5A])
        let err = try #require(HIDPPMessage.decode([0x10, 0x03, 0x8F, 0x00, 0x1B, 0x08, 0x00]))
        #expect(err.answers(req))
        #expect(err.errorCode == 0x08)
    }

    @Test func ignoresReplyForOtherDevice() throws {
        let req = HIDPPMessage(reportID: .short, deviceIndex: 1, featureIndex: 0, function: 1, softwareID: 0xB)
        let other = try #require(HIDPPMessage.decode([0x10, 0x02, 0x00, 0x1B, 0, 0, 0]))
        #expect(!other.answers(req))
    }

    @Test func notificationsDoNotMatchRequests() throws {
        let req = HIDPPMessage(reportID: .short, deviceIndex: 1, featureIndex: 6, function: 1, softwareID: 0xB)
        let note = try #require(HIDPPMessage.decode([0x11, 0x01, 0x06, 0x00, 92, 4, 0] + Array(repeating: 0, count: 13)))
        #expect(!note.answers(req))
    }
}

@Suite("Report descriptor")
struct ReportDescriptorTests {
    @Test func findsHIDPPReportIDs() {
        // Usage page 0xFF00, collection, report ID 0x10 ..., report ID 0x11 ...
        let d: [UInt8] = [0x06, 0x00, 0xFF, 0x09, 0x01, 0xA1, 0x01, 0x85, 0x10, 0x75, 0x08, 0x95, 0x06,
                          0x85, 0x11, 0x95, 0x13, 0xC0]
        #expect(ReportDescriptor.reportIDs(in: d) == [0x10, 0x11])
    }

    @Test func skipsLongItemsAndFourByteData() {
        let d: [UInt8] = [0xFE, 0x02, 0x00, 0xAA, 0xBB, 0x27, 0xFF, 0xFF, 0x00, 0x00, 0x85, 0x02]
        #expect(ReportDescriptor.reportIDs(in: d) == [0x02])
    }
}

@Suite("DPI")
struct DPITests {
    /// The range stream read from a PRO X 2 DEX (feature 0x2202, pages 0–2 concatenated).
    static let proX2DexStream: [UInt8] = [
        0x00, 0x64, 0xE0, 0x01, 0x00, 0xC8, 0xE0, 0x02, 0x01, 0xF4, 0xE0, 0x05, 0x03,
        0xE8, 0xE0, 0x0A, 0x07, 0xD0, 0xE0, 0x14, 0x13, 0x88, 0xE0, 0x32, 0x27, 0x10,
        0xE0, 0x64, 0x4E, 0x20, 0xE0, 0x7D, 0x7D, 0x00, 0xE0, 0xC8, 0xAB, 0xE0, 0x00,
    ]

    @Test func parsesMultiStepRanges() {
        let s = DPIInfo.Supported.parse(Self.proX2DexStream)
        #expect(s.minimum == 100)
        #expect(s.maximum == 44000)
        guard case let .ranges(r) = s else { Issue.record("expected ranges"); return }
        #expect(r.map(\.step) == [1, 2, 5, 10, 20, 50, 100, 125, 200])
        #expect(r.first == DPIInfo.Range(min: 100, max: 200, step: 1))
        #expect(r.last == DPIInfo.Range(min: 32000, max: 44000, step: 200))
    }

    @Test func parsesPlainList() {
        #expect(DPIInfo.Supported.parse([0x01, 0x90, 0x03, 0x20, 0x00, 0x00]) == .list([400, 800]))
    }
}

@Suite("Onboard profiles")
struct OnboardProfileTests {
    @Test func crcMatchesStandardCheckValue() {
        #expect(CRC16.ccittFalse(Array("123456789".utf8)) == 0x29B1)
    }

    /// First 0x50 bytes of the PRO X 2 DEX active profile (sector 1), rest of the sector 0xFF.
    static func sampleSector() -> [UInt8] {
        var b: [UInt8] = [
            0x00, 0x00, 0x00, 0x00, 0x20, 0x03, 0x20, 0x03, 0x02, 0xB0, 0x04, 0xB0, 0x04, 0x02, 0x40, 0x06,
            0x40, 0x06, 0x02, 0x60, 0x09, 0x60, 0x09, 0x02, 0x80, 0x0C, 0x80, 0x0C, 0x02, 0x00, 0x00, 0x00,
            0x00, 0xFF, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x3C, 0x00, 0x2C, 0x01,
            0x80, 0x01, 0x00, 0x01, 0x80, 0x01, 0x00, 0x02, 0x80, 0x01, 0x00, 0x04, 0x80, 0x01, 0x00, 0x08,
            0x80, 0x01, 0x00, 0x10,
        ]
        b += [UInt8](repeating: 0xFF, count: 255 - b.count)
        return b
    }

    @Test func decodesRateAndDPIStages() throws {
        var p = try #require(OnboardProfile(bytes: Self.sampleSector(), format: 7))
        p.updateCRC()
        #expect(p.reportRateHz == 125)
        #expect(p.dpiStages.map(\.x) == [800, 1200, 1600, 2400, 3200])
        #expect(p.defaultDPIIndex == 0)
        #expect(p.crcIsValid)
    }

    @Test func changingRateKeepsEverythingElseAndFixesCRC() throws {
        var original = try #require(OnboardProfile(bytes: Self.sampleSector(), format: 7))
        original.updateCRC()
        var updated = original
        updated.reportRateIndex = 3
        #expect(!updated.crcIsValid)
        updated.updateCRC()
        #expect(updated.crcIsValid)
        #expect(updated.reportRateHz == 1000)
        let changed = zip(original.bytes, updated.bytes).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        // Only the rate byte and the two CRC bytes may differ.
        #expect(Set(changed).isSubset(of: [0, 253, 254]))
        #expect(changed.contains(0))
    }

    @Test func refusesUnknownFormats() {
        #expect(OnboardProfile(bytes: Self.sampleSector(), format: 3) == nil)
    }

    @Test func parsesDescription() throws {
        let d = try #require(OnboardDescription.parse([0x01, 0x07, 0x01, 0x05, 0x01, 0x05, 0x10, 0x00, 0xFF, 0x0A]))
        #expect(d.profileFormat == 7)
        #expect(d.profileCount == 5)
        #expect(d.sectorSize == 255)
    }
}

@Suite("Smoothness analyzer")
struct SmoothnessTests {
    /// Evenly spaced reports with a little jitter, in bursts separated by pauses.
    static func stream(hz: Double, seconds: Double, jitter: Double = 0.00002, drop: Int = 0) -> [Double] {
        var t: [Double] = []
        var x = 0.0
        var i = 0
        var rng = SystemRandomNumberGenerator()
        while x < seconds {
            i += 1
            if drop > 0, i % drop == 0 { x += 1 / hz; continue }
            t.append(x + Double.random(in: -jitter...jitter, using: &rng))
            x += 1 / hz
        }
        return t
    }

    @Test func detectsLowReportRateAsChoppy() {
        let r = SmoothnessAnalyzer.analyze(timestamps: Self.stream(hz: 125, seconds: 4), displayHz: 120)
        #expect(abs(r.reportRateHz - 125) < 3)
        #expect(r.verdict == .choppy)
    }

    @Test func thousandHertzOnOneTwentyIsSmooth() {
        let r = SmoothnessAnalyzer.analyze(timestamps: Self.stream(hz: 1000, seconds: 4), displayHz: 120)
        #expect(abs(r.reportRateHz - 1000) < 20)
        #expect(abs(r.reportsPerFrame - 8.33) < 0.2)
        #expect(r.frameUnevennessPercent < 10)
        #expect(r.verdict == .smooth)
    }

    @Test func countsDropouts() {
        let r = SmoothnessAnalyzer.analyze(timestamps: Self.stream(hz: 1000, seconds: 4, drop: 10), displayHz: 120)
        #expect(r.dropoutPercent > 5)
        #expect(r.verdict == .choppy)
    }

    @Test func ignoresPausesBetweenMovements() {
        let a = Self.stream(hz: 1000, seconds: 1)
        let b = Self.stream(hz: 1000, seconds: 1).map { $0 + 3 } // 2 s pause
        let r = SmoothnessAnalyzer.analyze(timestamps: a + b, displayHz: 120)
        #expect(r.dropouts == 0)
        #expect(abs(r.movingSeconds - 2) < 0.05)
    }

    @Test func tooLittleMovement() {
        let r = SmoothnessAnalyzer.analyze(timestamps: [0, 0.001, 0.002], displayHz: 60)
        #expect(r.verdict == .notEnoughData)
    }
}

@Suite("Battery")
struct BatteryTests {
    @Test func voltageEstimate() {
        #expect(BatteryStatus.estimatePercent(millivolts: 4200) == 100)
        #expect(BatteryStatus.estimatePercent(millivolts: 3400) == 0)
        let mid = BatteryStatus.estimatePercent(millivolts: 3811)
        #expect(mid == 50)
    }

    @Test func labels() {
        #expect(BatteryStatus(percent: 92, level: .full, charging: .discharging).label == "92%")
        #expect(BatteryStatus(percent: 40, level: .good, charging: .charging).label == "40%, charging")
    }
}

@Suite("System checks")
struct SystemCheckTests {
    @Test func matchesMouseUtilitiesByNameBundleOrAgentLabel() {
        #expect(SystemChecks.mouseUtility(matching: ["SteerMouse Manager"]) == "SteerMouse")
        #expect(SystemChecks.mouseUtility(matching: ["jp.plentycom.boa.SteerMouse"]) == "SteerMouse")
        #expect(SystemChecks.mouseUtility(matching: ["com.logi.ghub.agent"]) == "Logitech G HUB")
    }

    @Test func ignoresUnrelatedApps() {
        // System helpers whose names merely mention another app must not match.
        #expect(SystemChecks.mouseUtility(matching: ["AutoFill (SteerMouse)", "com.apple.AutoFill"]) == nil)
        #expect(SystemChecks.mouseUtility(matching: ["Safari", "com.apple.Safari"]) == nil)
    }
}

@Suite("DPI editing")
struct DPIEditingTests {
    @Test func snapsToTheSensorsStepSize() {
        let s = DPIInfo.Supported.parse(DPITests.proX2DexStream)
        #expect(s.snap(803) == 805)      // 500–1000 range steps by 5
        #expect(s.snap(1234) == 1230)    // 1000–2000 range steps by 10
        #expect(s.snap(1236) == 1240)
        #expect(s.snap(33_333) == 33_400) // 32000–44000 range steps by 200
        #expect(s.snap(50) == 100)       // clamps to minimum
        #expect(s.snap(99_999) == 44_000) // clamps to maximum
        #expect(DPIInfo.Supported.list([400, 800, 1600]).snap(1000) == 800)
    }

    @Test func writesStagesAndKeepsLiftOff() throws {
        var p = try #require(OnboardProfile(bytes: OnboardProfileTests.sampleSector(), format: 7))
        p.setDPIStages([400, 800, 1600, 3200, 6400])
        p.defaultDPIIndex = 2
        p.updateCRC()
        #expect(p.dpiStages.map(\.x) == [400, 800, 1600, 3200, 6400])
        #expect(p.dpiStages.map(\.y) == [400, 800, 1600, 3200, 6400])
        #expect(p.dpiStages.allSatisfy { $0.liftOff == 2 })
        #expect(p.defaultDPIIndex == 2)
        #expect(p.reportRateHz == 125) // untouched
        #expect(p.crcIsValid)
        // Nothing outside the DPI table, default index and CRC changed.
        var original = try #require(OnboardProfile(bytes: OnboardProfileTests.sampleSector(), format: 7))
        original.updateCRC()
        let changed = Set(zip(original.bytes, p.bytes).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset))
        #expect(changed.isSubset(of: Set([1]).union(4..<29).union([253, 254])))
    }

    @Test func dpiAbove255EncodesLittleEndian() throws {
        var p = try #require(OnboardProfile(bytes: OnboardProfileTests.sampleSector(), format: 7))
        p.setDPIStages([44_000, 800, 1200, 1600, 2400])
        #expect(Array(p.bytes[4...7]) == [0xE0, 0xAB, 0xE0, 0xAB])
    }
}

@Suite("Pointer curves")
struct PointerCurveTests {
    @Test func linearCurveIsIdentity() {
        let c = AccelCurve(index: 0, gainLinear: 1, tangentSpeedLinear: 8)
        #expect(c.output(4) == 4)
        #expect(abs(c.output(12) - 12) < 1e-9)
    }

    @Test func curvesAreContinuousAndIncreasing() {
        for c in PointerControl.defaultCurves {
            var last = 0.0
            for x in stride(from: 0.1, through: 30, by: 0.1) {
                let y = c.output(x)
                #expect(y >= last - 1e-9, "curve \(c.index) decreases at \(x)")
                last = y
            }
            if c.tangentSpeedLinear > 0 {
                let t = c.tangentSpeedLinear
                #expect(abs(c.output(t + 1e-6) - c.output(t - 1e-6)) < 1e-3)
            }
        }
    }

    @Test func blendsBetweenNeighbours() {
        let curves = [AccelCurve(index: 0, gainLinear: 1), AccelCurve(index: 2, gainLinear: 3)]
        let mid = AccelCurve.blended(curves, speed: 1)
        #expect(abs(mid(10) - 20) < 1e-9)
        #expect(abs(AccelCurve.blended(curves, speed: 5)(10) - 30) < 1e-9) // clamps to last curve
    }

    @Test func parsesRegistryFixedPoint() throws {
        let c = try #require(AccelCurve(registry: ["HIDAccelIndex": 65536, "HIDAccelGainLinear": 62915, "HIDAccelGainParabolic": 69468, "HIDAccelTangentSpeedLinear": 563610]))
        #expect(c.index == 1)
        #expect(abs(c.gainLinear - 0.96) < 0.001)
        #expect(abs(c.tangentSpeedLinear - 8.6) < 0.001)
    }
}

@Suite("Input settings")
struct InputSettingsTests {
    @Test func recognisesGames() {
        let s = InputSettings()
        #expect(s.isGame(bundleID: "com.riotgames.LeagueofLegends.GameClient", name: "League of Legends"))
        #expect(s.isGame(bundleID: "com.riotgames.LeagueofLegends.LeagueClientUx", name: "League of Legends"))
        #expect(s.isGame(bundleID: nil, name: "cs2"))
        #expect(s.isGame(bundleID: "com.valvesoftware.cs2", name: "Counter-Strike 2"))
        #expect(!s.isGame(bundleID: "com.valvesoftware.steam", name: "Steam"))
        #expect(!s.isGame(bundleID: "com.apple.Safari", name: "Safari"))
        #expect(!s.isGame(bundleID: "com.alitara.kurimouse", name: "KuriMouse"))
    }

    @Test func passthroughWhenNothingChanged() {
        var s = InputSettings()
        #expect(s.isPassthrough)
        s.buttonActions[3] = .standard
        #expect(s.isPassthrough)
        s.buttonActions[3] = .back
        #expect(!s.isPassthrough)
    }

    @Test func roundTripsThroughJSON() throws {
        var settings = KuriSettings()
        settings.input.reverseMouseScroll = true
        settings.input.scrollSpeed = 1.5
        settings.input.buttonActions = [3: .back, 4: .forward, 2: .missionControl]
        settings.pointerSpeed["046d:c54d"] = 0.8
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kuri-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try settings.save(to: url)
        #expect(KuriSettings.load(from: url) == settings)
    }

    @Test func missingFileGivesDefaults() {
        #expect(KuriSettings.load(from: URL(fileURLWithPath: "/nonexistent/kuri.json")) == KuriSettings())
    }
}

@Suite("Scroll transform")
struct ScrollTransformTests {
    @Test func reversesAndScales() {
        var t = ScrollTransform(reverse: true, speed: 2)
        #expect(t.lines(1) == -2)
        #expect(t.continuous(10) == -20)
    }

    @Test func slowSpeedCarriesRemainder() {
        var t = ScrollTransform(reverse: false, speed: 0.5)
        let out = (0..<4).map { _ in t.lines(1) }
        #expect(out.reduce(0, +) == 2) // four notches at half speed = two lines
        #expect(out.contains(0))
    }

    @Test func identityLeavesDeltasAlone() {
        var t = ScrollTransform(reverse: false, speed: 1)
        #expect(t.lines(3) == 3)
        #expect(t.continuous(-7.5) == -7.5)
    }
}

@Suite("Pointer raw mode")
struct PointerRawModeTests {
    @Test func recognisesRawValue() {
        #expect(PointerControl.isRaw(PointerControl.rawValue))
        #expect(PointerControl.isRaw(-65536.0 / 65536))
        #expect(!PointerControl.isRaw(0))
        #expect(!PointerControl.isRaw(1))
    }
}

@Suite("Smooth scrolling")
struct SmoothScrollTests {
    /// Run the glide to the end at 120 frames per second; return total distance and frame count.
    static func glide(_ m: inout SmoothScrollModel) -> (x: Double, y: Double, frames: Int) {
        var tx = 0.0, ty = 0.0, frames = 0
        while m.isActive, frames < 10_000 {
            let (dx, dy) = m.advance(dt: 1.0 / 120)
            tx += dx; ty += dy; frames += 1
        }
        return (tx, ty, frames)
    }

    @Test func oneNotchScrollsExactlyOneStep() {
        var m = SmoothScrollModel(tau: 0.18)
        m.addNotches(x: 0, y: 1, speed: 1, at: 0)
        let r = Self.glide(&m)
        #expect(abs(r.y - SmoothScrollModel.pixelsPerNotch) < 1e-9) // nothing lost or added
        #expect(r.frames > 10)  // spread over many frames: a glide, not a jump
        #expect(r.frames < 200) // and it ends
    }

    @Test func easesOut() {
        var m = SmoothScrollModel(tau: 0.18)
        m.addNotches(x: 0, y: -1, speed: 1, at: 0)
        let first = abs(m.advance(dt: 1.0 / 120).y)
        for _ in 0..<20 { _ = m.advance(dt: 1.0 / 120) }
        let later = abs(m.advance(dt: 1.0 / 120).y)
        #expect(first > later) // fast start, gentle stop
    }

    @Test func quickNotchesScrollFurther() {
        var slow = SmoothScrollModel(tau: 0.18)
        slow.addNotches(x: 0, y: 1, speed: 1, at: 0)
        slow.addNotches(x: 0, y: 1, speed: 1, at: 0.5)
        var fast = SmoothScrollModel(tau: 0.18)
        fast.addNotches(x: 0, y: 1, speed: 1, at: 0)
        fast.addNotches(x: 0, y: 1, speed: 1, at: 0.03)
        #expect(Self.glide(&fast).y > Self.glide(&slow).y)
    }

    @Test func reversingCatchesThePage() {
        var m = SmoothScrollModel(tau: 0.18)
        for i in 0..<5 { m.addNotches(x: 0, y: 1, speed: 1, at: Double(i)) }
        m.addNotches(x: 0, y: -1, speed: 1, at: 10)
        #expect(Self.glide(&m).y < 0) // the big downward glide was cancelled
    }

    @Test func smoothnessMapsToGlideLength() {
        #expect(SmoothScrollModel.tau(forSmoothness: 0) < SmoothScrollModel.tau(forSmoothness: 1))
        #expect(SmoothScrollModel.tau(forSmoothness: -5) == SmoothScrollModel.tau(forSmoothness: 0))
    }

    @Test func settingsMakeEngineActive() {
        var s = InputSettings()
        s.smoothScrolling = true
        #expect(!s.isPassthrough)
        s = InputSettings()
        s.gestureButton = 3
        #expect(!s.isPassthrough)
    }
}

@Suite("Gestures")
struct GestureTests {
    @Test func recognisesEachDirectionOnce() {
        var t = GestureTracker()
        #expect(t.add(dx: 30, dy: 5) == nil)
        #expect(t.add(dx: 40, dy: 5) == .right)
        #expect(t.add(dx: 200, dy: 0) == nil) // one gesture per press
        var u = GestureTracker()
        #expect(u.add(dx: 3, dy: -70) == .up)
        var l = GestureTracker()
        #expect(l.add(dx: -61, dy: 10) == .left)
        var d = GestureTracker()
        #expect(d.add(dx: 0, dy: 61) == .down)
    }

    @Test func smallJitterIsAClick() {
        var t = GestureTracker()
        for _ in 0..<10 { _ = t.add(dx: 2, dy: -2) }
        #expect(!t.fired)
    }

    @Test func gestureSettingSurvivesSaving() throws {
        var s = KuriSettings()
        s.input.gestureButton = 4
        s.input.smoothScrolling = true
        s.input.smoothness = 0.8
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kuri-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try s.save(to: url)
        #expect(KuriSettings.load(from: url) == s)
    }
}

@Suite("Scroll phases")
struct ScrollPhaseTests {
    /// (scrollPhase, momentumPhase) pairs for readability.
    static func pairs(_ steps: [ScrollPhaseStep]) -> [[Int64]] { steps.map { [$0.scrollPhase, $0.momentumPhase] } }

    @Test func notchThenGlideIsTouchThenMomentum() {
        var s = ScrollPhaseSequencer()
        #expect(Self.pairs(s.frame(newInput: true, finished: false)) == [[1, 0]])          // touch began
        #expect(Self.pairs(s.frame(newInput: false, finished: false)) == [[4, 0], [0, 1]]) // touch ended, momentum begins
        #expect(Self.pairs(s.frame(newInput: false, finished: false)) == [[0, 2]])         // coasting
        #expect(Self.pairs(s.frame(newInput: false, finished: true)) == [[0, 2], [0, 3]])  // last move, momentum end
        #expect(s.state == .idle)
    }

    @Test func mostOfTheGlideIsMomentum() {
        // Simulate a full floaty glide from one notch: almost every moving frame must be momentum,
        // so macOS never treats a long glide as a finger held down at the page edge.
        var model = SmoothScrollModel(tau: SmoothScrollModel.tau(forSmoothness: 1))
        var seq = ScrollPhaseSequencer()
        model.addNotches(x: 0, y: 1, speed: 1, at: 0)
        var newInput = true
        var touchFrames = 0, momentumFrames = 0
        while model.isActive {
            _ = model.advance(dt: 1.0 / 120)
            for step in seq.frame(newInput: newInput, finished: !model.isActive) where step.carriesDelta {
                if step.scrollPhase != 0 { touchFrames += 1 } else { momentumFrames += 1 }
            }
            newInput = false
        }
        #expect(touchFrames == 1)
        #expect(momentumFrames > 20)
        #expect(seq.state == .idle)
    }

    @Test func newNotchCatchesTheGlide() {
        var s = ScrollPhaseSequencer()
        _ = s.frame(newInput: true, finished: false)
        _ = s.frame(newInput: false, finished: false)
        #expect(Self.pairs(s.frame(newInput: true, finished: false)) == [[0, 3], [1, 0]]) // end momentum, new touch
    }

    @Test func stoppingClosesOpenPhase() {
        var s = ScrollPhaseSequencer()
        _ = s.frame(newInput: true, finished: false)
        #expect(Self.pairs(s.finish()) == [[4, 0]])
        _ = s.frame(newInput: true, finished: false)
        _ = s.frame(newInput: false, finished: false)
        #expect(Self.pairs(s.finish()) == [[0, 3]])
        #expect(s.finish().isEmpty)
    }

    @Test func everyPhaseIsClosed() {
        // Random notch patterns always end idle with balanced began/ended and begin/end.
        for seed in 0..<50 {
            var rng = SystemRandomNumberGenerator()
            var model = SmoothScrollModel(tau: 0.2)
            var seq = ScrollPhaseSequencer()
            var all: [ScrollPhaseStep] = []
            var t = 0.0
            for frame in 0..<400 {
                var input = false
                if frame < 200, Int.random(in: 0..<12, using: &rng) == 0 {
                    model.addNotches(x: 0, y: Bool.random() ? 1 : -1, speed: 1, at: t)
                    input = true
                }
                _ = model.advance(dt: 1.0 / 120)
                t += 1.0 / 120
                if input || seq.state != .idle { all += seq.frame(newInput: input, finished: !model.isActive) }
            }
            all += seq.finish()
            #expect(all.filter { $0.scrollPhase == 1 }.count == all.filter { $0.scrollPhase == 4 }.count, "seed \(seed)")
            #expect(all.filter { $0.momentumPhase == 1 }.count == all.filter { $0.momentumPhase == 3 }.count, "seed \(seed)")
        }
    }
}

@Suite("Profiles")
struct ProfileTests {
    @Test func oldSettingsBecomeTheDefaultProfile() throws {
        let legacy = """
        {"input":{"buttonActions":{"3":"back"},"gameApps":["com.riotgames."],"gameModeEnabled":false,
          "reverseMouseScroll":true,"scrollSpeed":1.5,"smoothScrolling":true,"smoothness":0.7},
         "pointerSpeed":{"046d:c54d":0.8}}
        """
        let s = try JSONDecoder().decode(KuriSettings.self, from: Data(legacy.utf8))
        #expect(s.profiles.count == 1)
        #expect(s.profiles[0].isDefault)
        #expect(s.profiles[0].input.reverseMouseScroll)
        #expect(s.profiles[0].input.smoothScrolling)
        #expect(s.profiles[0].input.buttonActions[3] == .back)
        #expect(s.profiles[0].pointerSpeed["046d:c54d"] == 0.8)
        #expect(s.gameModeEnabled == false)
        #expect(s.gameApps == ["com.riotgames."])
        #expect(s.manualProfileID == MouseProfile.defaultID)
    }

    @Test func appProfileWinsWhileItsAppIsInFront() {
        var s = KuriSettings()
        let league = s.addProfile(named: "League")
        s.update(league.id) { $0.apps = ["com.riotgames.LeagueofLegends.GameClient"] }
        let work = s.addProfile(named: "Work")
        s.manualProfileID = work.id

        let inGame = s.resolve(bundleID: "com.riotgames.LeagueofLegends.GameClient", name: "League of Legends")
        #expect(inGame.profile.id == league.id)
        #expect(inGame.automatic)

        let elsewhere = s.resolve(bundleID: "com.apple.Safari", name: "Safari")
        #expect(elsewhere.profile.id == work.id)
        #expect(!elsewhere.automatic)
    }

    @Test func prefixAndNameMatching() {
        #expect(AppMatcher.matches(["com.riotgames."], bundleID: "com.riotgames.LeagueofLegends.LeagueClientUx", name: nil))
        #expect(AppMatcher.matches(["cs2"], bundleID: nil, name: "cs2"))
        #expect(AppMatcher.matches(["com.adobe.Photoshop"], bundleID: "com.adobe.Photoshop", name: "Photoshop"))
        #expect(!AppMatcher.matches(["com.adobe.Photoshop"], bundleID: "com.adobe.Illustrator", name: "Illustrator"))
        #expect(!AppMatcher.matches([""], bundleID: "x", name: "x"))
    }

    @Test func engineSettingsUseGlobalGameMode() {
        var s = KuriSettings()
        s.gameModeEnabled = false
        s.gameApps = ["com.example.game"]
        var p = s.addProfile(named: "P")
        p.input.gameModeEnabled = true
        p.input.gameApps = []
        let e = s.engineSettings(for: p)
        #expect(e.gameModeEnabled == false)
        #expect(e.gameApps == ["com.example.game"])
    }

    @Test func defaultProfileCantBeDeleted() {
        var s = KuriSettings()
        let p = s.addProfile(named: "Temp")
        s.manualProfileID = p.id
        s.deleteProfile(MouseProfile.defaultID)
        #expect(s.profiles.contains { $0.isDefault })
        s.deleteProfile(p.id)
        #expect(s.profiles.count == 1)
        #expect(s.manualProfileID == MouseProfile.defaultID)
    }

    @Test func duplicateCopiesSettingsButNotApps() {
        var s = KuriSettings()
        var src = s.addProfile(named: "Src")
        s.update(src.id) { $0.input.smoothScrolling = true; $0.apps = ["com.a"]; $0.dpiStage = 2 }
        src = s.profile(src.id)!
        let copy = s.addProfile(named: "Copy", copying: src)
        #expect(copy.id != src.id)
        #expect(copy.input.smoothScrolling)
        #expect(copy.dpiStage == 2)
        #expect(copy.apps.isEmpty)
    }

    @Test func profilesRoundTrip() throws {
        var s = KuriSettings()
        let p = s.addProfile(named: "FPS")
        s.update(p.id) { $0.symbol = "scope"; $0.pointerSpeed["1532:0099"] = 0.5; $0.apps = ["cs2"] }
        s.manualProfileID = p.id
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kuri-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try s.save(to: url)
        #expect(KuriSettings.load(from: url) == s)
    }
}

@Suite("Device catalog")
struct DeviceCatalogTests {
    @Test func identifiesBrandsByVendorID() {
        #expect(DeviceCatalog.brand(vendorID: 0x046D, product: "USB Receiver", manufacturer: "Logitech")?.name == "Logitech")
        #expect(DeviceCatalog.brand(vendorID: 0x1532, product: "Razer DeathAdder V3", manufacturer: "")?.name == "Razer")
        #expect(DeviceCatalog.brand(vendorID: 0x1038, product: "Aerox 3", manufacturer: "")?.name == "SteelSeries")
        #expect(DeviceCatalog.brand(vendorID: 0x1B1C, product: "M65", manufacturer: "")?.macSupport == .macApp)
    }

    @Test func identifiesChipsetBrandsByName() {
        // Generic chipset vendor ID, real brand only in the name.
        #expect(DeviceCatalog.brand(vendorID: 0x258A, product: "Glorious Model O", manufacturer: "")?.name == "Glorious")
        #expect(DeviceCatalog.brand(vendorID: 0x1234, product: "ZOWIE EC2-CW", manufacturer: "")?.macSupport == .noSoftware)
        #expect(DeviceCatalog.brand(vendorID: 0x9999, product: "Generic Mouse", manufacturer: "") == nil)
    }
}
