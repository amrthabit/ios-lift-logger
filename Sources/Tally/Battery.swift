import SwiftUI
import TallyKit

/// THE REST BATTERY, drawn as the phone's own (his ask, 2026-10-11): an outline
/// with the nub on the right, the fill inside, the lightning bolt while it is
/// charging, and the percentage large. The rest clock moved out beside it.
///
/// WHAT 80 PERCENT MEANS. It is eight reps at the weight on the bar: the charge
/// is the "at least N" of the set he is about to do against the reps he wants,
/// scaled so the target is 80 percent and a full battery is a quarter more than
/// asked for. So it moves with the weight - heavier, emptier - and with rest,
/// and it buzzes the phone once when it reaches the target. The target is eight
/// to start; a TAP on the battery offers 5, 6, 8, 10, 12, 15 above it,
/// remembered per exercise.
///
/// CLAMPED TO WHAT FIVE MINUTES OF REST CAN REACH (his ask, 2026-10-11: "15 reps
/// at 135 bench, I'm gonna wait forever"). A target is only offered, and only
/// used, if this weight will have that many reps in it after at most five more
/// minutes; past that the target in force is the most it will reach. With no max on the lift yet (a first time), it falls
/// back to the tank's own charge, which has no weight in it.
struct BatteryView: View {
    @EnvironmentObject private var store: Store
    let config: SetConfig
    let since: Date

    /// Per-exercise target reps, as JSON `{machine: reps}`. A preference, so it
    /// is kept across launches.
    @AppStorage("targetReps") private var targets = "{}"
    static let choices = [5, 6, 8, 10, 12, 15]

    private var target: Int {
        let map = (try? JSONDecoder().decode([String: Int].self, from: Data(targets.utf8))) ?? [:]
        return map[config.exercise.machine] ?? 8
    }

    private func setTarget(_ reps: Int) {
        var map = (try? JSONDecoder().decode([String: Int].self, from: Data(targets.utf8))) ?? [:]
        map[config.exercise.machine] = reps
        if let data = try? JSONEncoder().encode(map), let text = String(data: data, encoding: .utf8) {
            targets = text
        }
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    /// Held, to choose the target (his ask, 2026-10-11): a popover of reps.
    @State private var choosing = false

    static let height: CGFloat = 38
    static let width: CGFloat = 80

    /// THE BATTERY (left of the weight), flush with the foot of the number, and
    /// the target it stands for centred above it.
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let cap = Self.reachable(store, config, at: context.date)
            let want = Self.clamp(target, to: cap)
            let state = Self.state(store.reach(config, at: context.date), target: want)
            VStack(alignment: .center, spacing: 3) {
                // NO "N reps" OVER IT any more (2026-10-11): the battery says reps
                // itself, and the target is in its popover.
                if let state {
                    battery(state)
                        .onChange(of: state.ready) { was, now in
                            // ONE BUZZ, on the way up through the target.
                            if now && !was { Self.buzz() }
                        }
                }
            }
            .frame(width: Self.width + 6)
            .contentShape(Rectangle())
            .onTapGesture {
                #if canImport(UIKit)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                #endif
                Coach.did("battery")
                choosing.toggle()
            }
            .floating($choosing) {
                VStack(spacing: 10) {
                    Text("target reps")
                        .font(S.font(size: S.small, weight: .bold))
                        .foregroundStyle(S.dim)
                    HStack(spacing: 6) {
                        ForEach(Self.offered(cap), id: \.self) { n in
                            Text("\(n)")
                                .font(S.font(size: S.body, weight: .black))
                                .monospacedDigit()
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: S.cornerPill)
                                    .fill(S.fg.opacity(n == want ? 0.28 : 0.10)))
                                .foregroundStyle(n == want ? S.live : S.fg)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    setTarget(n)
                                    choosing = false
                                    // A new target moves the moment it is
                                    // reached: the lock screen and the buzz.
                                    store.mirror()
                                }
                        }
                    }
                }
            }
        }
    }

    /// The most reps this weight will have in it after five more minutes of
    /// rest. Nil when there is nothing to read (no max yet, or past it): then
    /// nothing is clamped.
    static func reachable(_ store: Store, _ config: SetConfig, at now: Date) -> Int? {
        store.reach(config, at: now.addingTimeInterval(300))?.atLeast
    }

    static func clamp(_ want: Int, to cap: Int?) -> Int {
        guard let cap else { return want }
        return max(1, min(want, cap))
    }

    /// The choices that five minutes can reach; when even the smallest cannot,
    /// the one number that can.
    static func offered(_ cap: Int?) -> [Int] {
        guard let cap else { return choices }
        let fit = choices.filter { $0 <= cap }
        return fit.isEmpty ? [max(1, cap)] : fit
    }

    /// WHETHER THE NEXT SET IS READY, for the `start set` button too: green when
    /// the battery is past its notch (his ask, 2026-10-11). With nothing to read
    /// - the day's first set, or a lift with no history - there is nothing to
    /// wait for, so it is ready.
    /// The target saved for this exercise, before any clamp.
    static func storedTarget(_ machine: String) -> Int {
        let map = (try? JSONDecoder().decode([String: Int].self,
                    from: Data((UserDefaults.standard.string(forKey: "targetReps") ?? "{}").utf8))) ?? [:]
        return map[machine] ?? 8
    }

    static func isReady(_ store: Store, _ config: SetConfig, at now: Date) -> Bool {
        let map = (try? JSONDecoder().decode([String: Int].self,
                    from: Data((UserDefaults.standard.string(forKey: "targetReps") ?? "{}").utf8))) ?? [:]
        let want = clamp(map[config.exercise.machine] ?? 8, to: reachable(store, config, at: now))
        return state(store.reach(config, at: now), target: want)?.ready ?? true
    }

    struct Charge: Equatable {
        let level: Double      // 0...1
        let ready: Bool
        /// Reps this weight has in it now, unfloored; nil with no max to read.
        var reps: Double? = nil
        /// The floored "at least N".
        var atLeast: Int? = nil
    }

    /// The charge: the reps this weight has in it against the reps wanted,
    /// target at 80 percent; or the tank's own with no max to read.
    static func state(_ reading: Store.ReachReading?, target: Int) -> Charge? {
        guard let reading else { return nil }
        if let n = reading.atLeast {
            // THE LEVEL FROM THE UNFLOORED REPS, so it creeps up a percent at a
            // time through the rest; READY from the floored N, so the buzz and
            // the green still agree with the "at least" on screen.
            let reps = reading.repsLeft ?? Double(n)
            return Charge(level: min(1, reps / (Double(target) / 0.8)), ready: n >= target,
                          reps: reps, atLeast: n)
        }
        if let b = reading.battery {
            return Charge(level: b.level, ready: b.isReady)
        }
        return nil
    }

    static func buzz() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    /// THE BATTERY AS IOS 26 DRAWS IT: no outline, a soft track with the level
    /// filled in it, the charge as two digits inside, and the spark after them
    /// while it is charging. Two tones split at the fill edge so the number reads
    /// over the filled part and the empty part alike.
    private func battery(_ state: Charge) -> some View {
        let w = Self.width, h = Self.height
        // IOS'S COLOURS, with the threshold moved (his ask, 2026-10-11): amber
        // while it charges, green once past 80 percent - the notch - and that
        // is all. Full is still green.
        let colour = state.ready ? S.live : S.amber
        let percent = Int((state.level * 100).rounded())
        // REPS, NOT PERCENT (his ask, 2026-10-11): "the text should be how many
        // reps, not an arbitrary percentage". One decimal while it climbs to the
        // target, so it visibly moves every second; past it, the whole "at
        // least N". The target still sits at 80 percent of the fill, just not
        // printed. With no max to read (a first time) it falls back to percent.
        let text: String = {
            guard let reps = state.reps, let n = state.atLeast else { return "\(percent)" }
            return state.ready ? "\(n)" : String(format: "%.1f", reps)
        }()
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                shape.fill(S.fg.opacity(0.22))
                shape.fill(colour)
                    .frame(width: max(h * 0.5, w * state.level))
                    .animation(.linear(duration: 1), value: state.level)
                // WHITE, always (his ask, 2026-10-11), over the fill and the
                // track alike.
                label(text, charging: !state.ready).foregroundStyle(.white)
            }
            .frame(width: w, height: h)
            .clipShape(shape)
            // THE NUB: there, and quiet.
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                   bottomTrailingRadius: 2, topTrailingRadius: 2)
                .fill(S.fg.opacity(0.22))
                .frame(width: 3, height: h * 0.34)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text) reps")
    }

    private func label(_ text: String, charging: Bool) -> some View {
        HStack(spacing: 1) {
            Text(text)
                .font(S.font(size: 22, weight: .black))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if charging {
                Image(systemName: "bolt.fill").font(S.font(size: 15, weight: .bold))
            }
        }
        .frame(width: Self.width)
    }
}

/// ONE SMALL LINE IN THE EXERCISE CARD: `at least 12   vol 2,220   e1rm 252`.
///
/// It was a 32 point line under the weight, and it took more room than a
/// reading should (his call, 2026-10-11). The card is where he looks for what
/// this lift is, so the reading lives there, under the name, small and dim with
/// only N in the live colour. Recomputed every second, so N climbs while he
/// rests and moves the moment the weight does.
///
/// - `at least N`: a FLOOR and labelled one. Checked against his log, true on
///   87 percent of working sets. See `Reach.atLeast`.
/// - `vol`: what this set would move at N reps, the weight times N. Pounds only;
///   for bodyweight it would be mostly him.
/// - `ef1rm`: estimated FRESH 1RM, the estimate N is worked from, the same number the MCP reports.
///   Not for bodyweight lifts: a dip "e1rm" includes him (SPEC, the e1RM line).
///
/// Nothing here says what to do with any of it.
struct ReadingLine: View {
    @EnvironmentObject private var store: Store
    let config: SetConfig
    /// THE BATTERY ALREADY SAYS N (his ask, 2026-10-11): while it is up,
    /// "at least N" here would be the same number twice, so it drops out.
    var batteryShown = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let reading = store.reach(config, at: context.date)
            let machine = config.exercise.machine
            // TODAY'S BEST SO FAR AGAINST THE LAST FIVE SESSIONS: the line that
            // used to sit under the card at rest, kept here beside the numbers
            // it is about (his ask, 2026-10-11).
            let vsFive = store.openSession.flatMap {
                Estimate.line(for: machine, today: $0.id, sessions: store.doc.sessions,
                              sets: store.doc.sets)
            }
            // TILES, NOT A SENTENCE (2026-10-11 cleanup): each number large
            // over its small label, the way the battery and the clock read,
            // instead of one dim run-on line to be read word by word.
            let tiles: [(String, String, Color)] = {
                // THE EXERCISE'S OWN NUMBERS ONLY (his ask, 2026-10-11): ef1rm,
                // ec1rm, the change against the last five. "at least" and vol
                // hang on the weight on the bar, which is outside the card, so
                // they made the same exercise read differently in the middle
                // and at the edge. The battery carries the reps now.
                var out: [(String, String, Color)] = []
                if let reading, config.unit == .lb {
                    if let max = reading.max {
                        out.append((Shown.number(max.rounded(), machine: machine), "ef1rm", S.fg))
                    }
                    if let current = reading.current {
                        out.append((Shown.number(current.rounded(), machine: machine), "ec1rm", S.fg))
                    }
                }
                if let change = vsFive?.change, let over = vsFive?.over {
                    out.append((String(format: "%@%.1f%%", change >= 0 ? "+" : "", change),
                                "vs last \(over)", change >= 0 ? S.live : S.dim))
                }
                return out
            }()
            HStack(alignment: .top, spacing: 18) {
                ForEach(tiles.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tiles[i].0)
                            .font(S.font(size: S.body + 2, weight: .black))
                            .foregroundStyle(tiles[i].2)
                            .contentTransition(.numericText())
                        Text(tiles[i].1)
                            .font(S.font(size: S.small - 3, weight: .bold))
                            .foregroundStyle(S.dim)
                    }
                }
                Spacer(minLength: 0)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .animation(.easeOut(duration: 0.3), value: tiles.map(\.0))
        }
    }

    private func pair(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(label).foregroundStyle(S.dim)
            Text(value).foregroundStyle(S.fg)
        }
    }
}

/// THE REST CLOCK, right of the weight: how long it has been since the last set.
struct RestClock: View {
    @EnvironmentObject private var store: Store
    let config: SetConfig
    let since: Date
    /// Tapped, to show reps against rest (his ask, 2026-10-11).
    @State private var charting = false

    var body: some View {
        // THE BATTERY'S TWIN (his ask, 2026-10-11): the same box, track, corner
        // and type as the battery's body on the other side of the weight, so the
        // row reads as a pair around the number. The body only, not the nub
        // (his correction, same day).
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(clockText(max(0, Int(context.date.timeIntervalSince(since)))))
                .font(S.font(size: 22, weight: .black))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(width: BatteryView.width, height: BatteryView.height)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(S.fg.opacity(0.22)))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Coach.did("clock")
            charting.toggle()
        }
        .floating($charting) {
            RestCurve(config: config, since: since)
                .environmentObject(store)
        }
    }
}

/// REPS AGAINST REST, for the set he is about to do (his ask, 2026-10-11):
/// "when I click the timer, it should show time vs reps and a green line on
/// where we reached". The curve is `reach` read at every point of the rest -
/// the same reps the battery shows, so the two cannot disagree - the dashed
/// line is the target, and the green line is now.
///
/// Drawn by hand with paths, as `Progression` is: the app uses no chart
/// framework, and a line and two rules do not need one.
struct RestCurve: View {
    @EnvironmentObject private var store: Store
    let config: SetConfig
    let since: Date

    static let size = CGSize(width: 280, height: 170)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = max(0, context.date.timeIntervalSince(since))
            // FIVE MINUTES, or a bit past now if he has rested longer: the
            // target is clamped to what five minutes reaches, so that is the
            // span that matters.
            let span = max(300, now * 1.15)
            let points = stride(from: 0.0, through: span, by: span / 60).map { t in
                (t, reps(at: since.addingTimeInterval(t)))
            }
            let top = max(1, (points.compactMap(\.1).max() ?? 1) * 1.1)
            let want = BatteryView.clamp(BatteryView.storedTarget(config.exercise.machine),
                                         to: BatteryView.reachable(store, config, at: context.date))
            let here = reps(at: context.date)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("reps vs rest")
                        .foregroundStyle(S.dim)
                    Spacer()
                    if let here {
                        Text(String(format: "%.1f at %@", here, clockText(Int(now))))
                            .foregroundStyle(S.live)
                    }
                }
                .font(S.font(size: S.small, weight: .bold))
                .monospacedDigit()
                // PLAIN AXES (his ask, 2026-10-11): a y axis of reps with whole
                // ticks down the left, an x axis of minutes along the bottom,
                // labels outside both. The plot sits in the corner they make.
                let yTicks = Self.ticks(top: top)
                let minutes = Int(span / 60)
                let xEvery = minutes > 6 ? 2 : 1
                GeometryReader { geo in
                    let left: CGFloat = 22, bottom: CGFloat = 16
                    let w = geo.size.width - left, h = geo.size.height - bottom
                    let x = { (t: Double) in left + CGFloat(t / span) * w }
                    let y = { (r: Double) in h - CGFloat(r / top) * h }
                    ZStack(alignment: .topLeading) {
                        // Grid lines at the y ticks, faint.
                        ForEach(yTicks, id: \.self) { r in
                            Path { p in
                                p.move(to: CGPoint(x: left, y: y(Double(r))))
                                p.addLine(to: CGPoint(x: left + w, y: y(Double(r))))
                            }
                            .stroke(S.fg.opacity(0.08), lineWidth: 1)
                            Text("\(r)")
                                .font(S.font(size: S.small - 3, weight: .bold))
                                .foregroundStyle(S.dim)
                                .monospacedDigit()
                                .position(x: left - 10, y: y(Double(r)))
                        }
                        // Minute ticks and labels.
                        ForEach(Array(stride(from: 0, through: minutes, by: xEvery)), id: \.self) { m in
                            Path { p in
                                p.move(to: CGPoint(x: x(Double(m) * 60), y: h))
                                p.addLine(to: CGPoint(x: x(Double(m) * 60), y: h + 4))
                            }
                            .stroke(S.dim, lineWidth: 1)
                            Text("\(m)m")
                                .font(S.font(size: S.small - 3, weight: .bold))
                                .foregroundStyle(S.dim)
                                .monospacedDigit()
                                .position(x: x(Double(m) * 60), y: h + 11)
                        }
                        // The axes.
                        Path { p in
                            p.move(to: CGPoint(x: left, y: 0))
                            p.addLine(to: CGPoint(x: left, y: h))
                            p.addLine(to: CGPoint(x: left + w, y: h))
                        }
                        .stroke(S.dim, lineWidth: 1.5)
                        // The target, dashed.
                        Path { p in
                            p.move(to: CGPoint(x: left, y: y(Double(want))))
                            p.addLine(to: CGPoint(x: left + w, y: y(Double(want))))
                        }
                        .stroke(S.amber.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        // The curve.
                        Path { p in
                            var started = false
                            for (t, r) in points {
                                guard let r else { continue }
                                let pt = CGPoint(x: x(t), y: y(r))
                                if started { p.addLine(to: pt) } else { p.move(to: pt); started = true }
                            }
                        }
                        .stroke(S.fg, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        // NOW, in green, with a dot where the curve is.
                        Path { p in
                            p.move(to: CGPoint(x: x(now), y: 0))
                            p.addLine(to: CGPoint(x: x(now), y: h))
                        }
                        .stroke(S.live, lineWidth: 2)
                        if let here {
                            Circle().fill(S.live)
                                .frame(width: 8, height: 8)
                                .position(x: x(now), y: y(here))
                        }
                    }
                }
                .frame(width: Self.size.width, height: Self.size.height)
                HStack(spacing: 12) {
                    key(S.fg, "reps you have")
                    key(S.amber, "target \(want)")
                    key(S.live, "now")
                }
                .font(S.font(size: S.small - 3, weight: .bold))
                .foregroundStyle(S.dim)
            }
            .frame(width: Self.size.width)
        }
    }

    /// Whole-rep ticks up the y axis: every 2 to 12, every 5 past it.
    static func ticks(top: Double) -> [Int] {
        let every = top > 25 ? 10 : top > 12 ? 5 : 2
        return Array(stride(from: 0, through: Int(top), by: every))
    }

    private func key(_ colour: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(colour).frame(width: 10, height: 3)
            Text(text)
        }
    }

    /// Unfloored reps at a moment; nil with no max to read.
    private func reps(at date: Date) -> Double? {
        store.reach(config, at: date)?.repsLeft
    }
}
