// OuisprWidgets/LiveActivityInk.swift
// The ink character, its words and its two buttons, as the Live Activity draws them (lot 1.12).
import ActivityKit
import SwiftUI
import OuisprCore

// MARK: - Pose

/// What the character does in one Live Activity state. Each case is drawn from the app's
/// own geometry (`InkGeometry`), so the island shows the same character as the app.
enum LiveInkPose: Equatable {
    /// Two eyes at rest (standby, and the minimal view while recording).
    case rest
    /// Eyes closed to two dots: standby paused by a call (#353).
    case asleep
    /// The logo's wave, its three middle ondulations following the voice.
    case listening(levels: [Double])
    /// One crest, low while transcribing, taller while the Smart mode writes.
    case working(tall: Bool)
    /// Two laughing eyes: the text is written.
    case done
    /// Half-closed eyes, drawn muted: the dictation failed.
    case failed

    /// The pose of a dictation phase. `followsVoice` is false where the owner wants the
    /// eyes even while recording (the minimal view, bench of 29 Nov 2026).
    static func of(
        _ state: OuisprLiveActivityAttributes.ContentState,
        followsVoice: Bool = true
    ) -> LiveInkPose {
        switch state.phase {
        case .standby:
            return state.isPaused ? .asleep : .rest
        case .recording:
            return followsVoice ? .listening(levels: voiceLevels(state.waveformLevels)) : .rest
        case .transcribing:
            return .working(tall: false)
        case .processing:
            return .working(tall: true)
        case .ready:
            return .done
        case .failed:
            return .failed
        }
    }

    /// The three middle ondulations' heights: the logo's 18 / 42 / 27, each scaled by the
    /// voice level the app pushes once a second. The app sends five levels (the island's
    /// old five bars); the middle three are the ones under the wave's three tall lobes.
    static func voiceLevels(_ levels: [Float]) -> [Double] {
        let middle: [Float]
        switch levels.count {
        case 0: middle = [0.5, 0.5, 0.5]
        case 1, 2: middle = Array(repeating: levels[0], count: 3)
        case 3, 4: middle = Array(levels.prefix(3))
        default: middle = Array(levels[1...3])
        }
        return zip(middle, InkGeometry.baseHeights).map { level, height in
            height / 42 * min(1, max(0, Double(level)))
        }
    }

    /// A key that changes only when the pose changes kind, so the 0.6 s morph plays on a
    /// phase change and not on every once-a-second voice update.
    var kind: Int {
        switch self {
        case .rest: return 0
        case .asleep: return 1
        case .listening: return 2
        case .working(let tall): return tall ? 4 : 3
        case .done: return 5
        case .failed: return 6
        }
    }
}

// MARK: - Strands

/// The character as two strands of the same number of points, plus one stroke width.
///
/// WHY two strands of `count` points for every pose: SwiftUI can only interpolate a
/// shape between two values of the same length. Two eyes are two strands; the wave and
/// the crest are cut in their middle into a left and a right strand; the laughing eyes
/// are two arcs. So any pose blends into any other point by point, and the stroke
/// « se transforme » instead of fading (owner's choice, bench of 29 Nov 2026).
struct LiveInkStrands: Equatable {
    /// Points per strand. 24 is smooth enough for a 50 pt wave and cheap to archive.
    static let count = 24

    /// x0, y0, x1, y1… for the left strand, then the right one, then the stroke width.
    /// In the app's 240 pt character space: origin at the centre, y down.
    var values: [Double]

    init(_ pose: LiveInkPose) {
        let strands: [[InkPoint]]
        let width: Double
        switch pose {
        case .rest:
            strands = Self.eyes(blink: 0)
            width = InkGeometry.eyeWidth
        case .asleep:
            strands = Self.eyes(blink: 0.85)
            width = InkGeometry.eyeWidth
        case .failed:
            strands = Self.eyes(blink: 0.55)
            width = InkGeometry.eyeWidth
        case .listening(let levels):
            let pose = InkPose(levels: levels, phase: 0, clock: 0)
            strands = Self.halves(InkGeometry.halfLength) { InkGeometry.wave($0, pose) }
            width = InkGeometry.strokeWidth
        case .working(let tall):
            // The crest at the low and the high point of its 1.6 s breath: a Live
            // Activity has no clock of its own, so each stage holds one of the two.
            let pose = InkPose(levels: InkPose.still.levels, phase: 0, clock: tall ? 0.8 : 0)
            strands = Self.halves(0.6 * InkGeometry.halfLength) { InkGeometry.bump($0, pose) }
            width = InkGeometry.strokeWidth
        case .done:
            strands = Self.laughingEyes()
            width = InkGeometry.strokeWidth
        }
        values = strands.flatMap { $0.flatMap { [$0.x, $0.y] } } + [width]
    }

    init(values: [Double]) {
        self.values = values
    }

    // MARK: Poses as strands

    /// The resting eyes, read from the app's own held frame so the island's eyes are
    /// exactly the app's (capsules 9.7 pt wide, 18 pt tall, 38 pt apart).
    private static let restingEyes: [(top: InkPoint, bottom: InkPoint)] = {
        let frame = InkGeometry.held(.resting, pose: .still)
        return frame.shapes.compactMap { shape in
            guard case let .stroke(points, _) = shape, let top = points.first, let bottom = points.last else {
                return nil
            }
            return (top, bottom)
        }
    }()

    /// Each eye as a vertical strand, its height shortened by `blink` (0 open, 1 shut).
    private static func eyes(blink: Double) -> [[InkPoint]] {
        restingEyes.map { eye in
            let centreY = (eye.top.y + eye.bottom.y) / 2, half = (eye.bottom.y - eye.top.y) / 2 * (1 - blink)
            return sample(count) { s in InkPoint(eye.top.x, centreY - half + 2 * half * s) }
        }
    }

    /// A line from -half to +half, cut in its middle: the left strand runs left to
    /// centre, the right one centre to right, so the left eye becomes the left half.
    private static func halves(_ half: Double, _ height: (Double) -> Double) -> [[InkPoint]] {
        [-1.0, 1].map { side in
            sample(count) { s in
                let x = side < 0 ? -half + half * s : half * s
                return InkPoint(x, height(x))
            }
        }
    }

    /// The two laughing eyes as raised arcs, the centre line of the app's `happyEye`
    /// once it has settled: radius 9.5 pt, 0.95 of it in height, 3 pt under the eyes'
    /// centre. Those three numbers are internal to `InkGeometry`, so they are restated
    /// here with it as their source.
    private static func laughingEyes() -> [[InkPoint]] {
        let radius = 9.5
        return restingEyes.map { eye in
            let side: Double = eye.top.x < 0 ? -1 : 1
            let centreX = abs(eye.top.x), baseline = (eye.top.y + eye.bottom.y) / 2 + 3
            return sample(count) { s in
                let angle = Double.pi * (1 - s)
                return InkPoint(side * (centreX - radius * cos(angle)), baseline - radius * 0.95 * sin(.pi * s))
            }
        }
    }

    private static func sample(_ count: Int, _ point: (Double) -> InkPoint) -> [InkPoint] {
        (0..<count).map { point(Double($0) / Double(count - 1)) }
    }
}

extension LiveInkStrands: VectorArithmetic {
    static var zero: LiveInkStrands { LiveInkStrands(values: []) }

    static func + (lhs: LiveInkStrands, rhs: LiveInkStrands) -> LiveInkStrands {
        LiveInkStrands(values: combine(lhs.values, rhs.values, +))
    }

    static func - (lhs: LiveInkStrands, rhs: LiveInkStrands) -> LiveInkStrands {
        LiveInkStrands(values: combine(lhs.values, rhs.values, -))
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    /// `zero` is empty, so two vectors of different lengths blend as if the shorter one
    /// were padded with zeros (the same rule as `InkStrokeVector`).
    private static func combine(_ lhs: [Double], _ rhs: [Double], _ op: (Double, Double) -> Double) -> [Double] {
        (0..<max(lhs.count, rhs.count)).map { index in
            op(index < lhs.count ? lhs[index] : 0, index < rhs.count ? rhs[index] : 0)
        }
    }
}

// MARK: - Shape

/// The character as one filled outline: each strand stroked with round caps.
/// `animatableData` is every point and the width, so a change of pose inside an
/// animation moves the ink from one pose to the next.
struct LiveInkShape: Shape {
    var strands: LiveInkStrands
    /// Points per unit of the app's 240 pt character space.
    let scale: CGFloat

    var animatableData: LiveInkStrands {
        get { strands }
        set { strands = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let values = strands.values
        let perStrand = LiveInkStrands.count * 2
        guard values.count >= 2 * perStrand + 1 else { return Path() }
        let width = CGFloat(max(0, values[2 * perStrand])) * scale
        guard width > 0.1 else { return Path() }
        func place(_ index: Int) -> CGPoint {
            CGPoint(x: rect.midX + CGFloat(values[index]) * scale, y: rect.midY + CGFloat(values[index + 1]) * scale)
        }
        var outline = Path()
        for strand in 0..<2 {
            let start = strand * perStrand
            var line = Path()
            line.move(to: place(start))
            for point in 1..<LiveInkStrands.count {
                line.addLine(to: place(start + 2 * point))
            }
            outline.addPath(line.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)))
        }
        return outline
    }
}

/// The character, sized for one presentation and animated between poses.
///
/// Motion (owner's choices, 29 Nov 2026): the stroke transforms into the next pose in
/// 0.6 s on a phase change; a voice update eases in 0.3 s. Nothing moves when the
/// screen is dimmed (`isLuminanceReduced`, Always-On).
struct LiveInkCharacter: View {
    let pose: LiveInkPose
    /// Points per unit of the app's 240 pt character space.
    let scale: CGFloat
    let ink: Color
    /// The box the character is drawn in; by default the wave's own width.
    var boxWidth: CGFloat?

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    /// The wave's full width plus its stroke, the widest pose: every pose is drawn in
    /// this box so the layout around the character does not move between phases.
    static func width(scale: CGFloat) -> CGFloat {
        CGFloat(2 * InkGeometry.halfLength + InkGeometry.strokeWidth) * scale
    }

    var body: some View {
        LiveInkShape(strands: LiveInkStrands(pose), scale: scale)
            .fill(ink.opacity(pose == .failed ? 0.55 : 1))
            .frame(width: boxWidth ?? Self.width(scale: scale))
            .animation(isLuminanceReduced ? nil : .easeInOut(duration: 0.6), value: pose.kind)
            .animation(isLuminanceReduced ? nil : .easeInOut(duration: 0.3), value: pose)
            .accessibilityHidden(true)
    }
}

// MARK: - Ink

/// The ink for one surface.
///
/// WHY chosen from `colorScheme` rather than the adaptive `Color.ouisprInk`: a Live
/// Activity is archived and drawn by the system, and a `UIColor` dynamic provider is
/// not guaranteed to be re-resolved there. Picking the value from the environment
/// the system renders with is.
enum LiveInk {
    /// The Dynamic Island is always black: the app's dark ink.
    static let island = Color(hex: 0xF4F6FB)

    /// The Lock Screen follows the system: dark ink on its light banner, light ink on
    /// its dark one (the app's `ouisprInk` values).
    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF4F6FB) : Color(hex: 0x14161B)
    }

    /// What is drawn on an ink disc: the surface the disc sits on.
    static func onInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0B0C0F) : Color(hex: 0xF7F8FA)
    }
}

// MARK: - Words

/// The state word next to the character, also the character's spoken name.
enum LiveInkWords {
    static func state(_ state: OuisprLiveActivityAttributes.ContentState) -> Text {
        switch state.phase {
        case .standby:
            return state.isPaused ? Text("Paused") : Text("On")
        case .recording:
            return Text("Recording...")
        case .transcribing:
            return Text("Transcribing...")
        case .processing:
            return Text("Processing...")
        case .ready:
            return Text("Transcription ready")
        case .failed:
            return Text("Error")
        }
    }
}

// MARK: - Buttons

/// The stop button: a dark square inside an ink disc. Same deep link as before.
struct LiveInkStopButton: View {
    let ink: Color
    let onInk: Color
    let diameter: CGFloat

    var body: some View {
        if let url = URL(string: "ouispr://stop") {
            Link(destination: url) {
                ZStack {
                    Circle().fill(ink)
                    RoundedRectangle(cornerRadius: diameter * 0.09, style: .continuous)
                        .fill(onInk)
                        .frame(width: diameter * 0.34, height: diameter * 0.34)
                }
                .frame(width: diameter, height: diameter)
            }
            .accessibilityLabel(Text("Stop dictation"))
        }
    }
}

/// The dictate button: the logo's three bars on an ink disc. Same deep link as before.
struct LiveInkMicButton: View {
    let ink: Color
    let onInk: Color
    let diameter: CGFloat

    var body: some View {
        if let url = URL(string: "ouispr://dictate") {
            Link(destination: url) {
                ZStack {
                    Circle().fill(ink)
                    // The keyboard mic's own bars (`InkMicGlyph.bars`), in their 24-unit box.
                    InkStrokesShape(InkMicGlyph.bars.strokes)
                        .fill(onInk)
                        .frame(width: diameter * 0.56, height: diameter * 0.56)
                }
                .frame(width: diameter, height: diameter)
            }
            .accessibilityLabel(Text("Dictate"))
        }
    }
}

/// The power button: turns standby off without opening the app, as before.
struct LiveInkPowerButton: View {
    let ink: Color
    let diameter: CGFloat

    var body: some View {
        Button(intent: StopStandbyIntent()) {
            Image(systemName: "power")
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .foregroundColor(ink)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(ink.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Stop Standby"))
    }
}

/// The elapsed recording time, in ink, its digits fixed-width so it does not jitter.
struct LiveInkTimer: View {
    let start: Date
    let ink: Color
    let size: CGFloat
    let width: CGFloat

    var body: some View {
        // `timerInterval` counts up from the start and, unlike `style: .timer`, lets the
        // text keep the frame it is given instead of claiming the full width.
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            // Past 9:59 (or an hour) the digits outgrow the frame: shrink, never cut.
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundColor(ink)
            .multilineTextAlignment(.trailing)
            .frame(width: width, alignment: .trailing)
    }
}
