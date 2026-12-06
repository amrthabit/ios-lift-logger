import SwiftUI
import TallyKit

/// EVERYTHING THE LOG KNOWS ABOUT ONE EXERCISE, opened from its card mid-set.
///
/// His ask: "a button to show more info on that exercise, like weight/reps
/// matrix along with stats of last time done". The progression line was taken
/// OFF this screen because a chart is a thing to read and reading is not the
/// job between sets - and that still holds for anything drawn there by
/// default. This is the opposite case: nothing appears until he asks, and it
/// goes the moment he taps.
///
/// THE SPOTLIGHT'S SHAPE, on purpose. Blur behind, one card, no chrome, a tap
/// anywhere puts it down. It is the app's existing answer to "show me one
/// thing, then get out of the way", and a second kind of overlay would be a
/// second thing to learn.
///
/// THREE BLOCKS, in the order he would ask:
///
/// 1. A line of counts - sessions, sets, the best ever at today's weight.
/// 2. LAST TIME, set by set, with its rests and feels, because "what did I do
///    last time" is the question this whole app was started to answer.
/// 3. THE GRID. Weight down the side, reps across the top, and a cell for
///    every pairing he has ever hit, shaded by how often. The furthest cell
///    right on a row is his best at that weight; last time's sets are lit, so
///    the cell to beat is the one just right of the green.
///
/// NO 1RM AND NO TONNAGE. Both are anti-features in SPEC, and the grid is the
/// honest version of what either would pretend to summarise.
struct ExerciseInfo: View {
    @EnvironmentObject private var store: Store
    let exercise: Exercise
    /// The weight on the bar right now, so its row can be found at a glance.
    let weight: Double?
    let close: () -> Void
    /// Whether the alternates are open for editing.
    @State private var editingAlternates = false
    /// The exercise's settings (today: its alternates), behind one button
    /// because they took room the numbers need (his ask, 2026-10-11).
    @State private var showingSettings = false
    /// The grid tile being read, and whether a finger is holding the grid.
    /// Up here because the SCROLL VIEW needs both: it must not scroll while
    /// he holds (the drag is reading tiles), and it scrolls itself to the
    /// readout, since he cannot.
    @State private var heldTile: History.Key?
    @State private var holding = false

    /// The panel's own rhythm. Wider than the session screen's `S.gap`: this
    /// is a lot of information on one card, and he asked for air between it.
    private static let space: CGFloat = 22

    var body: some View {
        let history = History(store: store, exercise: exercise)
        GeometryReader { screen in
            ScrollViewReader { scroller in
                ScrollView {
                    card(history)
                        // TAPS ON THE CARD STAY ON THE CARD. Only a tap outside
                        // it puts the panel down; tapping a number to read it
                        // closed the whole thing, the opposite of reading it.
                        .contentShape(Rectangle())
                        .onTapGesture {}
                        .padding(S.gap)
                        .frame(minHeight: screen.size.height, alignment: .center)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(holding)
                // DRAG IT AWAY: pulled past either end, the panel dismisses.
                // Bounces always, so a card shorter than the screen can be
                // dragged at all.
                .scrollBounceBehavior(.always)
                .onScrollGeometryChange(for: Bool.self) { g in
                    let top = -g.contentInsets.top
                    let bottom = max(top, g.contentSize.height - g.containerSize.height
                                     + g.contentInsets.bottom)
                    return g.contentOffset.y < top - 80 || g.contentOffset.y > bottom + 80
                } action: { _, pulledAway in
                    if pulledAway, !holding { close() }
                }
            }
        }
        .background(Color.black.opacity(0.45).ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }

    private func card(_ history: History) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // THE HEADER IS AT LEAST AS TALL AS THE DRAWING, so the first rule
            // below it always runs under the picture, never across it.
            VStack(alignment: .leading, spacing: 14) {
                Text(exercise.machine)
                    .font(S.font(size: 30, weight: .black))
                    .lineLimit(2)
                    // Clear of the drawing in the corner.
                    .padding(.trailing, 90)
                e1rm
            }
            .frame(minHeight: 100, alignment: .top)
            FirstTime("panel", FirstTime.text["panel"]!)
                .padding(.top, 10)

            // CONTAINERS, NOT RULES (his ask, 2026-10-11): each section is its
            // own block with air between, so the eye reads four things rather
            // than one column cut by hairlines.
            if history.sets.isEmpty {
                Text("first time. nothing logged yet")
                    .font(S.font(size: S.small))
                    .foregroundStyle(S.dim)
                    .padding(.top, 18)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    counts(history)
                    // ef1RM OVER TIME, under the headline it ends at (his ask,
                    // 2026-10-11). Pounds lifts, two sessions or more.
                    if history.unit == .lb {
                        let series = e1rmSeries
                        if E1rmChart.worthDrawing(series) {
                            box { E1rmChart(points: series, machine: exercise.machine,
                                            holding: $holding) }
                        }
                    }
                    box { lastTime(history) }
                    // THE GRID ABOVE THE WEEKS (his ask, 2026-10-11), and the
                    // estimate under it, so what he has done and what the model
                    // says he could do read as a pair.
                    box {
                        RepMatrix(history: history, current: weight,
                                  held: $heldTile, holding: $holding)
                    }
                    .zIndex(1)
                    if history.unit == .lb, let max = ef1rm {
                        box { EstimateMatrix(max: max, machine: exercise.machine,
                                             current: weight) }
                    }
                    box { weekly(history) }
                }
                .padding(.top, 18)
            }
            // THE EXERCISE'S SETTINGS, LAST (his ask, 2026-10-11): behind a
            // header row at the foot of the card, where it cannot sit on the
            // drawing or the ef1rm. Today that is the alternates.
            box {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        ReadingCaption("exercise settings")
                        Spacer()
                        Image(systemName: showingSettings ? "chevron.up" : "chevron.down")
                            .font(S.font(size: S.small, weight: .bold))
                            .foregroundStyle(S.dim)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showingSettings.toggle()
                            if !showingSettings { editingAlternates = false }
                        }
                    }
                    if showingSettings { alternates.transition(.opacity) }
                }
            }
            .padding(.top, 10)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // THE DRAWING, BIG AND FAINT, in the top right corner: the least busy
        // part of the card, beside a title that is one short line. A 28pt icon
        // beside the name was the same size as every list icon and said nothing
        // the name did not.
        .background(alignment: .topTrailing) {
            ExerciseIcon(exercise.machine, size: 96)
                .foregroundStyle(S.fg)
                .opacity(0.16)
                .padding(12)
                // A LITTLE IN FROM THE EDGE (his ask, 2026-10-11).
                .padding(.trailing, 14)
                .allowsHitTesting(false)
        }
        // The spotlight's card, for the spotlight's reason: black under the
        // tint, or the blurred screen comes through it.
        .background(
            RoundedRectangle(cornerRadius: S.corner)
                .fill(S.bg)
                .overlay(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.09)))
        )
    }

    /// ONE SECTION'S BLOCK, a step lighter than the card.
    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.06)))
    }

    // MARK: - The headline

    /// THE LIFT'S e1RM, AS THE PANEL'S HEADLINE (redesign, 2026-10-11): the
    /// canvas's lift card leads with the max. It is the estimate - recency and
    /// trust weighted, this gym only - that `at least N` is worked from and the
    /// MCP reports, so the panel, the session card and a chat agree. Pounds
    /// only: a bodyweight "e1rm" would mostly be him.
    /// The ef1RM as it stood after each session of this lift at this gym,
    /// oldest first: the estimate run with only the sessions up to that day.
    private var e1rmSeries: [E1rmChart.Point] {
        let here = store.liveSessions.filter { $0.gym == exercise.gym }
            .sorted { $0.startTs < $1.startTs }
        let withIt = Set(store.doc.sets.filter { $0.exercise == exercise }.map(\.sessionId))
        return here.filter { withIt.contains($0.id) }.compactMap { day in
            let upTo = here.filter { $0.startTs <= day.startTs }
            let at = day.endTs ?? day.startTs.addingTimeInterval(3600)
            return Estimate.estimate(of: exercise.machine, sessions: upTo, sets: store.doc.sets, now: at)
                .map { E1rmChart.Point(date: day.startTs, value: $0) }
        }
    }

    /// The lift's estimate, this gym only; the headline and the estimate grid.
    private var ef1rm: Double? {
        let here = store.liveSessions.filter { $0.gym == exercise.gym }
        return Estimate.estimate(of: exercise.machine, sessions: here,
                                 sets: store.doc.sets, now: Date())
    }

    @ViewBuilder private var e1rm: some View {
        if store.doc.sets.last(where: { $0.exercise == exercise })?.unit == .lb,
           let max = ef1rm {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Shown.number(max.rounded(), machine: exercise.machine))
                    .font(S.font(size: 44, weight: .black))
                    .foregroundStyle(S.live)
                    .monospacedDigit()
                Text(Shown.suffix(exercise.machine))
                    .font(S.font(size: S.body, weight: .bold))
                    .foregroundStyle(S.dim)
                Text("ef1rm")
                    .font(S.font(size: S.small, weight: .bold))
                    .foregroundStyle(S.dim)
                    .padding(.leading, 4)
            }
        }
    }

    // MARK: - Alternates

    /// WHAT STANDS IN FOR IT, best first: the list "machine taken" picks from.
    /// His to edit (2026-10-06): `edit` opens every exercise on the same split
    /// as chips, tap to add or remove; the order is the order added.
    private var alternates: some View {
        let list = store.alternates(for: exercise.machine)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("alternates")
                    .foregroundStyle(S.dim)
                Text(editingAlternates ? "done" : "edit")
                    .foregroundStyle(editingAlternates ? S.fg : S.dim)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: S.cornerPill)
                        .fill(S.fg.opacity(editingAlternates ? 0.16 : 0.08)))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) { editingAlternates.toggle() }
                    }
                Spacer()
            }
            .font(S.font(size: S.small))

            if editingAlternates {
                Flow(spacing: 6) {
                    ForEach(store.splitmates(of: exercise.machine), id: \.self) { name in
                        let at = list.firstIndex(of: name)
                        HStack(spacing: 4) {
                            if let at { Text("\(at + 1)").foregroundStyle(S.live) }
                            Text(name)
                        }
                        .font(S.font(size: S.small, weight: at == nil ? .regular : .semibold))
                        .foregroundStyle(at == nil ? S.dim : S.fg)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: S.cornerPill)
                            .fill(S.fg.opacity(at == nil ? 0.06 : 0.18)))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            var next = list
                            if let at { next.remove(at: at) } else { next.append(name) }
                            store.setAlternates(next, for: exercise.machine)
                        }
                    }
                }
                .transition(.opacity)
            } else if list.isEmpty {
                Text("none set")
                    .font(S.font(size: S.small))
                    .foregroundStyle(S.dim)
            } else {
                // SMALL PILLS, his ask: a comma list in body type read as a
                // sentence; these are separate machines.
                Flow(spacing: 6) {
                    ForEach(list, id: \.self) { name in
                        Text(name)
                            .font(S.font(size: S.small))
                            .foregroundStyle(S.fg)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: S.cornerPill)
                                .fill(S.fg.opacity(0.10)))
                    }
                }
            }
        }
    }

    // MARK: - Counts

    private func counts(_ history: History) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Figure("\(history.sessions.count)", "sessions")
            Figure("\(history.sets.count)", "sets")
            // BEST AT TODAY'S WEIGHT, not best ever. The heaviest set he ever
            // did is a number for another day; the one that matters with this
            // weight on the bar is how many reps it has ever gone for.
            if let weight, let best = history.best(at: weight) {
                Figure("\(best.reps) reps", "most at \(History.load(best.weight, history.unit, history.machine))")
            } else if let top = history.top {
                Figure(History.load(top.weight, history.unit, history.machine), "top set, \(top.reps) reps")
            }
        }
    }

    // MARK: - The week

    /// THIS WEEK AGAINST LAST WEEK, and the best week he has had.
    ///
    /// An anti-feature once ("no weekly tonnage"), overturned by him on
    /// 2026-10-06: "user competes with self on new week and it shows general
    /// weekly trends". Per exercise and per week, beside the grid and last
    /// time's sets, so it is a second reading and never the verdict.
    ///
    /// VOLUME IS POUNDS ONLY: every set's weight times its reps, summed over
    /// the week (Monday to Sunday). Bodyweight has no load to multiply, and
    /// plates per side never converts, so those show reps alone.
    @ViewBuilder private func weekly(_ history: History) -> some View {
        let weeks = history.weeks(8)
        let loaded = history.unit == .lb
        if let now = weeks.last {
            let last = weeks.dropLast().last
            let bestReps = weeks.map(\.reps).max() ?? 0
            let bestVolume = weeks.map(\.volume).max() ?? 0
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ReadingCaption("per week")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("this week").frame(width: 80, alignment: .trailing)
                    Text("last week").frame(width: 80, alignment: .trailing)
                    Text("best").frame(width: 72, alignment: .trailing)
                }
                .foregroundStyle(S.rule)
                weekRow("reps", now: Double(now.reps), last: last.map { Double($0.reps) },
                        best: Double(bestReps), unit: "")
                if loaded {
                    weekRow("volume", now: now.volume, last: last?.volume, best: bestVolume,
                            unit: " lb")
                }
                WeekBars(weeks: weeks, loaded: loaded)
                    .padding(.top, 8)
            }
            .font(S.font(size: S.small))
            .monospacedDigit()
        }
    }

    /// One measure across the three weeks. This week goes GREEN once it has
    /// passed last week, which is the whole game he described.
    private func weekRow(_ name: String, now: Double, last: Double?, best: Double,
                         unit: String) -> some View {
        let ahead = last.map { now > $0 && $0 > 0 } ?? false
        return HStack(spacing: 0) {
            Text(name).foregroundStyle(S.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(History.number(now) + unit)
                .fontWeight(.semibold)
                .foregroundStyle(ahead ? S.live : S.fg)
                .frame(width: 80, alignment: .trailing)
            Text(last.map { History.number($0) + unit } ?? "-")
                .foregroundStyle(S.dim)
                .frame(width: 80, alignment: .trailing)
            Text(History.number(best) + unit)
                .foregroundStyle(S.dim)
                .frame(width: 72, alignment: .trailing)
        }
        .lineLimit(1)
    }

    // MARK: - Last time

    @ViewBuilder private func lastTime(_ history: History) -> some View {
        if let last = history.sessions.last(where: { $0.id != store.openSession?.id }),
           let sets = history.bySession[last.id] {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ReadingCaption("last time")
                    Text(History.when(last.startTs))
                        .font(S.font(size: S.small, weight: .bold))
                        .foregroundStyle(S.fg)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 4)

                // THE SESSION CARD'S ROW (his ask, 2026-10-11): the pills and
                // rests the exercise card shows mid-session, one line scrolling
                // sideways from the newest. It was a numbered list with units
                // spelled out.
                SetStrip(count: sets.count, phase: "", guarded: false, bleed: false) {
                    ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                        if index > 0, let rest = set.restS {
                            RestPill(text: clockText(rest))
                        }
                        SetPill(weight: set.weightLabel,
                                reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                                load: nil, feel: set.feel, starred: set.edited ?? [])
                    }
                }
            }
        }
    }
}

/// A number and what it counts, at the size of a line rather than a headline.
private struct Figure: View {
    let value: String
    let label: String
    init(_ value: String, _ label: String) { self.value = value; self.label = label }

    var body: some View {
        // A TILE, like the stat tiles on every reading screen: the number big
        // and black, what it counts small under it.
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(S.font(size: 24, weight: .black))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(S.font(size: S.small - 1, weight: .medium))
                .foregroundStyle(S.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: S.cornerSmall).fill(S.fg.opacity(0.07)))
    }
}

/// THE LAST EIGHT WEEKS AS BARS, this one lit - and it SAYS what it is.
///
/// He asked "what does it report exactly". The answer is now written over it:
/// pounds moved per week (weight times reps, every set, Monday to Sunday), or
/// reps per week for bodyweight. And it can be READ: a finger held or dragged
/// across it names the bar under it - "week of Sep 29: 5,800 lb" - the touch
/// version of a hover, since a phone has none.
private struct WeekBars: View {
    let weeks: [History.Week]
    let loaded: Bool
    @State private var picked: Int?

    var body: some View {
        let values = weeks.map { loaded ? $0.volume : Double($0.reps) }
        let most = max(1, values.max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            Text(caption(values))
                .foregroundStyle(picked == nil ? S.rule : S.fg)
                .lineLimit(1)
            GeometryReader { box in
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                        let current = index == values.count - 1
                        let lit = picked == index
                        RoundedRectangle(cornerRadius: 2)
                            .fill(lit ? S.fg
                                  : current ? S.live : S.fg.opacity(value > 0 ? 0.30 : 0.08))
                            .frame(height: max(2, 36 * value / most))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 36, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let slot = Int(drag.location.x / max(1, box.size.width)
                                           * CGFloat(values.count))
                            picked = min(max(slot, 0), values.count - 1)
                        }
                        .onEnded { _ in picked = nil })
            }
            .frame(height: 36)
        }
    }

    private func caption(_ values: [Double]) -> String {
        guard let picked, weeks.indices.contains(picked) else {
            return loaded ? "pounds moved per week" : "reps per week"
        }
        let format = DateFormatter()
        format.dateFormat = "MMM d"
        let when = picked == weeks.count - 1 ? "this week"
            : "week of " + format.string(from: weeks[picked].start).lowercased()
        let amount = History.number(values[picked]) + (loaded ? " lb" : " reps")
        return "\(when): \(amount)"
    }
}

/// WEIGHT DOWN, REPS ACROSS, every pairing he has ever hit - as a HEATMAP.
///
/// Each cell is how many sets he has done at that weight and rep count. The
/// fill is the app's green, stronger the more sets (his ask: "more sets =
/// bolder"), so the numbers he owns stand out from the ones he touched once.
///
/// ONE CELL OUTLINED: last session's top set. It used to light every set of
/// the last session, back offs included, and the cell to beat is the top set.
/// Today's weight has its label lit.
/// THE ESTIMATE GRID (his ask, 2026-10-11: "another reps x weight that's
/// projected from the e1rm and shows tallies for if they're possible or not").
///
/// The same axes as the grid above it, but every cell is the MODEL, not the
/// log: the reps to failure the e1RM gives that weight, fresh (`Reach.
/// repsToFailure`), against the reps in that column, drawn as the tally he
/// would likely log - two (easy, 3 or more left), three (medium, 1 or 2 left),
/// four (heavy, at the limit) - or a dim dot where the column is past the
/// estimate. Rows run from about 95 percent of the e1RM down, on the plate
/// grid. A reading, like everything else here: the e1RM is a floor, so the
/// edge of the tallies is too.
private struct EstimateMatrix: View {
    let max: Double
    let machine: String
    let current: Double?

    private static let reps = Array(1...15)   // from a single (his ask)
    private static let label: CGFloat = 44

    private var weights: [Double] {
        let top = (max * 0.95 / 5).rounded(.down) * 5
        let step: Double = max > 200 ? 10 : 5
        return stride(from: top, to: Swift.max(step, max * 0.45), by: -step).prefix(8).map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ReadingCaption("estimated, fresh")
                .padding(.bottom, 6)
            HStack(spacing: 3) {
                Text("lb")
                    .frame(width: Self.label, alignment: .leading)
                    .foregroundStyle(S.rule)
                ForEach(Self.reps, id: \.self) { r in
                    Text("\(r)")
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(S.dim)
                }
            }
            .font(S.font(size: 10))
            .monospacedDigit()
            .padding(.bottom, 4)
            ForEach(weights, id: \.self) { w in
                let here = current.map { abs($0 - w) < 2.5 } ?? false
                let fails = Reach.repsToFailure(weight: w, max: max) ?? 1
                HStack(spacing: 3) {
                    Text(Shown.number(w, machine: machine))
                        .font(S.font(size: S.small, weight: here ? .bold : .regular))
                        .foregroundStyle(here ? S.fg : S.dim)
                        .lineLimit(1)
                        .frame(width: Self.label, alignment: .leading)
                    ForEach(Self.reps, id: \.self) { r in
                        cell(left: fails - Double(r))
                    }
                }
                .frame(height: 22)
            }
        }
    }

    /// One cell: the tally for that many reps left in reserve, or a dot past
    /// the estimate.
    @ViewBuilder private func cell(left: Double) -> some View {
        let feel: Feel? = left >= 3 ? .easy : left >= 1 ? .medium : left >= 0 ? .heavy : nil
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(S.fg.opacity(feel == nil ? 0.03 : 0.07))
            if let feel {
                FeelMark(feel, tight: true).scaleEffect(0.8)
            } else {
                Circle().fill(S.rule).frame(width: 3, height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RepMatrix: View {
    let history: History
    let current: Double?
    /// The tile being read, and whether the grid is held. Owned by the panel,
    /// which stops scrolling while held and scrolls to the readout.
    @Binding var held: History.Key?
    @Binding var holding: Bool

    static let detailID = "tile-detail"
    private static let space = "rep-grid"
    private static let rowHeight: CGFloat = 22
    private static let gap: CGFloat = 3

    /// Wider than this and the cells get too small to read standing up. The
    /// highest reps stay; it is the low end that is lost.
    private static let maxColumns = 14

    var body: some View {
        let weights = history.weights
        let reps = columns
        let most = max(1, history.grid.values.max() ?? 1)

        VStack(alignment: .leading, spacing: 3) {
            ReadingCaption("reps x weight")
                .padding(.bottom, 6)
            HStack(spacing: 3) {
                Text(history.unit == .bodyweight ? "" : history.unit == .lb ? "lb" : "plates")
                    .frame(width: Self.label, alignment: .leading)
                    .foregroundStyle(S.rule)
                ForEach(reps, id: \.self) { r in
                    Text("\(r)")
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(S.dim)
                }
            }
            .font(S.font(size: 10))
            .monospacedDigit()
            HStack {
                Spacer()
                Text("reps")
                    .font(S.font(size: 10))
                    .foregroundStyle(S.rule)
            }
            .padding(.bottom, 2)

            VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(weights, id: \.self) { w in
                let here = current.map { $0 == w } ?? false
                HStack(spacing: Self.gap) {
                    Text(history.weightLabel(w))
                        .font(S.font(size: S.small, weight: here ? .bold : .regular))
                        .foregroundStyle(here ? S.fg : S.dim)
                        .lineLimit(1)
                        .frame(width: Self.label, alignment: .leading)
                    ForEach(reps, id: \.self) { r in
                        let key = History.Key(weight: w, reps: r)
                        cell(count: history.grid[key] ?? 0,
                             top: history.lastTop == key, held: held == key, most: most)
                    }
                }
            }
            }
            // READ ON TOUCH, exactly as the weekly bars do: the readout shows
            // the moment a finger lands on a tile with sets, follows it across
            // tiles, STAYS on the last tile with sets while the finger crosses
            // an empty one or leaves the card, and clears on release. (A short
            // hold first was tried and felt like a different control.)
            .coordinateSpace(name: Self.space)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { drag in
                        if !holding { holding = true }
                        pick(at: drag.location, weights: weights, reps: reps)
                    }
                    .onEnded { _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            holding = false
                            held = nil
                        }
                    })

        }
        // THE READOUT FLOATS, IT IS NOT INSERTED (2026-10-11). It used to be a
        // block under the grid, and the panel scrolled to it: the content is
        // centred and the scroll moved it, so the grid slid under a finger that
        // was holding still, the finger landed on another tile, a readout of a
        // different height went in, and it slid again - a feedback loop. Now it
        // is an overlay ABOVE the grid, like a tooltip over the week section: it
        // takes no room, so nothing under the finger can move, and it is never
        // under the finger that is reading it.
        .overlay(alignment: .top) {
            if let held {
                tileDetail(held)
                    .alignmentGuide(.top) { d in d[.bottom] + 34 }
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .zIndex(1)
    }

    /// The tile under a point in the grid's own space, if it has sets. A point
    /// over an empty tile or off the grid keeps whatever was being read.
    private func pick(at point: CGPoint, weights: [Double], reps: [Int]) {
        let rowPitch = Self.rowHeight + Self.gap
        let row = Int(floor(point.y / rowPitch))
        guard weights.indices.contains(row), !reps.isEmpty else { return }
        let cells = gridWidth - Self.label - Self.gap
        let pitch = (cells + Self.gap) / CGFloat(reps.count)
        let column = Int(floor((point.x - Self.label - Self.gap) / pitch))
        guard reps.indices.contains(column) else { return }
        let key = History.Key(weight: weights[row], reps: reps[column])
        guard (history.grid[key] ?? 0) > 0, key != held else { return }
        withAnimation(.easeOut(duration: 0.18)) { held = key }
    }

    /// The grid's width, measured, for turning a finger into a column.
    @State private var gridWidth: CGFloat = 300

    /// `145 lb x 8 reps, 3 sets` and then each one: when, how long ago, how it felt.
    private func tileDetail(_ key: History.Key) -> some View {
        let sets = history.sets
            .filter { $0.weight == key.weight && $0.reps == key.reps }
            .sorted { $0.at > $1.at }
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(History.load(key.weight, history.unit, history.machine)) x \(key.reps) reps, "
                 + "\(sets.count) set\(sets.count == 1 ? "" : "s")")
                .font(S.font(size: S.small, weight: .semibold))
            ForEach(sets.prefix(8), id: \.id) { set in
                HStack(spacing: 8) {
                    Text(History.day(set.at))
                    Text(History.ago(set.at)).foregroundStyle(S.dim)
                    Spacer(minLength: 0)
                    if let feel = set.feel { FeelMark(feel) }
                }
            }
            if sets.count > 8 {
                Text("and \(sets.count - 8) more").foregroundStyle(S.dim)
            }
        }
        .font(S.font(size: S.small))
        .monospacedDigit()
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(Color(white: 0.16)))
        .overlay(RoundedRectangle(cornerRadius: S.corner).strokeBorder(S.fg.opacity(0.25), lineWidth: 1))
    }

    private static let label: CGFloat = 44

    /// The rep counts across the top: his whole range, or its top end when the
    /// range is wider than the screen.
    private var columns: [Int] {
        let all = history.grid.keys.map(\.reps)
        guard let low = all.min(), let high = all.max() else { return [] }
        return Array(max(low, high - Self.maxColumns + 1)...high)
    }

    private func cell(count: Int, top: Bool, held: Bool, most: Int) -> some View {
        // A floor so a single set is clearly a cell, and a ceiling so the white
        // count stays readable on the strongest green.
        let heat = count == 0 ? 0 : 0.18 + 0.62 * Double(count) / Double(most)
        // THE TILE BEING READ GOES SOLID WHITE, so the finger's tile is
        // unmistakable under the finger.
        return Text(count == 0 ? "" : "\(count)")
            .font(S.font(size: 10, weight: top || held ? .heavy : .medium))
            .monospacedDigit()
            .foregroundStyle(held ? S.bg : S.fg)
            .frame(maxWidth: .infinity)
            .frame(height: Self.rowHeight)
            .background(RoundedRectangle(cornerRadius: 3)
                .fill(held ? S.fg : count == 0 ? S.fg.opacity(0.04) : S.live.opacity(heat)))
            .overlay {
                if top && !held {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(S.fg, lineWidth: 1.5)
                }
            }
    }
}

// CHIPS THAT WRAP use `Flow`, the one flow layout (ContentView.swift).

/// One exercise's log, shaped once for the panel.
///
/// LIVE SESSIONS ONLY, the rule every other derived number in the app follows:
/// a deleted day is not a previous day, and the removed backfill is not his
/// history any more.
///
/// THE EXERCISE, NOT THE NAME. `Exercise` is a machine AT a gym, and numbers
/// from one never compare to numbers from the other, so neither does this.
private struct History {
    struct Key: Hashable { let weight: Double; let reps: Int }

    let sets: [LiftSet]
    /// The sessions it appears in, oldest first.
    let sessions: [Session]
    let bySession: [String: [LiftSet]]
    /// How many sets at each weight and rep count.
    let grid: [Key: Int]
    /// The pairings from the last session before today's, to light up.
    let lastKeys: Set<Key>
    /// THE ONE CELL TO OUTLINE: last session's top set, heaviest then most
    /// reps. Only that one - lighting every set of the last session lit the
    /// back offs too, and the cell to beat is the top set, not a back off.
    let lastTop: Key?
    let unit: TallyKit.Unit
    /// For the kg display: which exercise this is (see `Shown`).
    let machine: String

    @MainActor init(store: Store, exercise: Exercise) {
        let live = Dictionary(store.liveSessions.map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        let sets = store.doc.sets
            .filter { $0.exercise == exercise && live[$0.sessionId] != nil }
            .sorted { ($0.at, $0.seq) < ($1.at, $1.seq) }
        self.sets = sets
        let grouped = Dictionary(grouping: sets, by: \.sessionId)
        bySession = grouped.mapValues { $0.sorted { $0.seq < $1.seq } }
        sessions = grouped.keys.compactMap { live[$0] }.sorted { $0.startTs < $1.startTs }

        var grid: [Key: Int] = [:]
        for set in sets { grid[Key(weight: set.weight, reps: set.reps), default: 0] += 1 }
        self.grid = grid

        let open = store.openSession?.id
        let last = sessions.last(where: { $0.id != open })
        let lastSets = last.flatMap { grouped[$0.id] } ?? []
        lastKeys = Set(lastSets.map { Key(weight: $0.weight, reps: $0.reps) })
        lastTop = lastSets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
            .map { Key(weight: $0.weight, reps: $0.reps) }
        unit = sets.last?.unit ?? .lb
        machine = exercise.machine
    }

    struct Week { let start: Date; let reps: Int; let volume: Double }

    /// The last `count` weeks, oldest first, this one last. Weeks start on
    /// MONDAY whatever the locale says, so "this week" means the same thing
    /// every time he looks. Empty weeks are kept, as zeros: a gap is part of
    /// the trend.
    func weeks(_ count: Int) -> [Week] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = .current
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: Date())?.start
        else { return [] }
        var reps: [Date: Int] = [:]
        var volume: [Date: Double] = [:]
        for set in sets {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: set.at)?.start
            else { continue }
            reps[start, default: 0] += set.reps
            volume[start, default: 0] += set.weight * Double(set.reps)
        }
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek).map {
                Week(start: $0, reps: reps[$0] ?? 0, volume: volume[$0] ?? 0)
            }
        }
    }

    /// `sep 28` - the day a set happened.
    static func day(_ date: Date) -> String {
        let format = DateFormatter()
        format.dateFormat = "MMM d, yyyy"
        return format.string(from: date).lowercased()
    }

    /// `1y 2m 3d ago`, as much of it as is not zero; `today` for today.
    static func ago(_ date: Date) -> String {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month, .day],
                                            from: calendar.startOfDay(for: date),
                                            to: calendar.startOfDay(for: Date()))
        var out: [String] = []
        if let y = parts.year, y > 0 { out.append("\(y)y") }
        if let m = parts.month, m > 0 { out.append("\(m)m") }
        if let d = parts.day, d > 0 { out.append("\(d)d") }
        return out.isEmpty ? "today" : out.joined(separator: " ") + " ago"
    }

    /// A load with its unit spelled out: `145 lb`, `bodyweight`, `3 plates a side`.
    static func load(_ weight: Double, _ unit: TallyKit.Unit, _ machine: String) -> String {
        switch unit {
        case .lb: return "\(Shown.number(weight, machine: machine)) \(Shown.suffix(machine))"
        case .bodyweight: return "bodyweight"
        case .platesPerSide: return "\(weightText(weight)) plates a side"
        }
    }

    /// `5,800`, grouped, never a decimal: pounds moved is not a measurement
    /// that has a meaningful half.
    static func number(_ value: Double) -> String {
        Int(value.rounded()).formatted(.number.grouping(.automatic))
    }

    /// Every weight he has used, heaviest first.
    var weights: [Double] { Set(grid.keys.map(\.weight)).sorted(by: >) }

    /// Most reps ever at this weight.
    func best(at weight: Double) -> LiftSet? {
        sets.filter { $0.weight == weight }.max { $0.reps < $1.reps }
    }

    /// Heaviest set, ties broken by reps: the rule the day summary uses.
    var top: LiftSet? {
        sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }

    func weightLabel(_ weight: Double) -> String {
        switch unit {
        case .bodyweight: return bodyweightText(weight, machine: machine)
        case .platesPerSide: return "\(weightText(weight))/side"
        case .lb: return Shown.number(weight, machine: machine)
        }
    }

    /// `sep 28, 5 days ago`. `today` and `yesterday` rather than 0 and 1, for
    /// the reason the idle screen gives: he trains near midnight, and a zero
    /// there looks like a bug.
    static func when(_ date: Date) -> String {
        let format = DateFormatter()
        format.dateFormat = "MMM d"
        let day = format.string(from: date).lowercased()
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: Date())).day ?? 0
        switch days {
        case 0: return "\(day), today"
        case 1: return "\(day), yesterday"
        default: return "\(day), \(days) days ago"
        }
    }
}
