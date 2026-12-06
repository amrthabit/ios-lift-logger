import SwiftUI
import TallyKit

/// ONE EXERCISE OF A FINISHED DAY, as a container (his ask, 2026-10-11): what
/// the day did on this lift against what the log expected, every set, and the
/// way into the exercise's own screen. Tap the header for the exercise screen;
/// tap a set for the set screen.
struct ExerciseCard: View {
    @EnvironmentObject private var store: Store
    let session: Session
    let machine: String

    var body: some View {
        let day = store.liftDay(session: session, machine: machine)
        let exercise = day.sets.first?.lift.exercise ?? Exercise(machine: machine, gym: session.gym)
        VStack(spacing: 0) {
            // THE HEADER IS THE WAY IN to everything the log knows about the lift.
            // THE ICON SPANS BOTH LINES (his ask, 2026-10-11), as in as-run:
            // the drawing large on the left, the name and the day's reading
            // beside it, the same gap either side of the icon.
            HStack(alignment: .center, spacing: 14) {
                ExerciseIcon(machine, size: 52)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(machine)
                            .font(S.font(size: S.body + 2, weight: .black))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(S.font(size: S.small, weight: .bold))
                            .foregroundStyle(S.dim)
                    }
                    Surprise(day: day, machine: machine)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { store.panel = exercise }
            }

            VStack(spacing: 0) {
                ForEach(Array(day.sets.enumerated()), id: \.element.id) { index, reading in
                    Rectangle().fill(S.fg.opacity(0.08)).frame(height: 1)
                    SetRow(index: index + 1, reading: reading, machine: machine)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.18)) { store.setDetail = reading.lift }
                        }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }
}

/// THE DAY'S SURPRISE: best implied max against the estimate from before the
/// day, as a percentage and the two numbers it is made of.
struct Surprise: View {
    let day: LiftDay
    let machine: String

    /// TILES, NOT A SENTENCE (his ask, 2026-10-11: make "+2.8% vs ef1rm, 243
    /// today, 236 expected" look better): the change, today's best max and the
    /// one expected, each a number over its small label, the way the session
    /// card's stats read. The change is green when up.
    var body: some View {
        if let best = day.best, let expected = day.expected, let change = day.surprise {
            let up = change >= 0
            HStack(alignment: .top, spacing: 18) {
                tile(String(format: "%@%.1f%%", up ? "+" : "", change * 100),
                     "vs expected", up ? S.live : S.fg)
                tile(Shown.number(best.rounded(), machine: machine), "today", S.fg)
                tile(Shown.number(expected.rounded(), machine: machine), "expected", S.dim)
            }
        } else if let best = day.best {
            // A first time at this gym: nothing to be surprised against.
            tile(Shown.number(best.rounded(), machine: machine), "first ef1rm", S.fg)
        }
    }

    private func tile(_ value: String, _ label: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(S.font(size: S.body + 2, weight: .black))
                .monospacedDigit()
                .foregroundStyle(colour)
            Text(label)
                .font(S.font(size: S.small - 3, weight: .bold))
                .foregroundStyle(S.dim)
        }
        .lineLimit(1)
    }
}

private struct SetRow: View {
    @EnvironmentObject private var store: Store
    let index: Int
    let reading: LiftReading
    let machine: String

    var body: some View {
        let set = reading.lift
        HStack(spacing: 10) {
            Text("\(index)")
                .font(S.font(size: S.small, weight: .bold))
                .foregroundStyle(S.dim)
                .frame(width: 20, alignment: .leading)
            Text(set.label)
                .font(S.font(size: S.body, weight: .black))
                .monospacedDigit()
            if set.partials > 0 {
                Text("+\(set.partials)p")
                    .font(S.font(size: S.small, weight: .bold))
                    .foregroundStyle(S.dim)
            }
            // A PR, SAID WHAT KIND (his ask, 2026-10-11).
            switch store.record(for: set) {
            case .weight?:
                prBadge("PR heaviest")
            case .reps?:
                prBadge("PR reps")
            case nil:
                EmptyView()
            }
            Spacer(minLength: 8)
            if let rest = set.restLabel, index > 1 {
                Text(rest)
                    .font(S.font(size: S.small, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(S.dim)
            }
            if let feel = set.feel { FeelMark(feel) }
            Image(systemName: "chevron.right")
                .font(S.font(size: S.small - 3, weight: .bold))
                .foregroundStyle(S.rule)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func prBadge(_ text: String) -> some View {
        Text(text)
            .font(S.font(size: S.small - 3, weight: .black))
            .foregroundStyle(S.onLive)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(S.live))
    }
}

/// THE SET SCREEN: one set, in full, over the blurred screen. Tap anywhere to
/// put it down, like the exercise panel.
///
/// What was measured (rest, time under load, when), what was typed and whether
/// it was corrected, and what the model made of it: the fatigue it was done
/// under, the max it implies, and the reps it would have called from the day's
/// start against the reps he got.
struct SetDetail: View {
    @EnvironmentObject private var store: Store
    let set: LiftSet
    let close: () -> Void

    var body: some View {
        let machine = set.exercise.machine
        let session = store.doc.sessions.first { $0.id == set.sessionId }
        let day = session.map { store.liftDay(session: $0, machine: machine) }
        let reading = day?.sets.first { $0.lift.id == set.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ExerciseIcon(machine, size: 30).frame(width: 32, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(machine).font(S.font(size: S.body, weight: .black))
                        Text(when).font(S.font(size: S.small, weight: .bold)).foregroundStyle(S.dim)
                    }
                    Spacer()
                    if let feel = set.feel {
                        VStack(alignment: .trailing, spacing: 3) {
                            FeelMark(feel)
                            Text(feel.rawValue)
                                .font(S.font(size: S.small, weight: .bold))
                                .foregroundStyle(S.scale[min(Feel.allCases.firstIndex(of: feel) ?? 2, 4)])
                        }
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Shown.number(set.weight, machine: machine))
                        .font(S.font(size: 64, weight: .black)).monospacedDigit()
                    Text("\(set.unit == .lb ? Shown.suffix(machine) : set.unit == .bodyweight ? "bw" : "plates") x")
                        .font(S.font(size: S.body, weight: .bold)).foregroundStyle(S.dim)
                    Text("\(set.reps)")
                        .font(S.font(size: 64, weight: .black)).monospacedDigit().foregroundStyle(S.live)
                }

                StatTiles(tiles: tiles(reading))

                if let reading, let called = reading.called {
                    let diff = set.reps - called
                    ReadingCard("against the model") {
                        KeyValues(rows: [
                            ("it would have called", "at least \(called)"),
                            ("you did", "\(set.reps)  (\(diff >= 0 ? "+" : "")\(diff))"),
                            ("fatigue going in", "\(Int((reading.fatigue * 100).rounded()))%"),
                            ("this set implies", reading.implied.map { "ef1rm \(Shown.number($0.rounded(), machine: machine))" } ?? "nothing (warm-up)"),
                        ])
                    }
                } else if let reading, let implied = reading.implied {
                    ReadingCard("against the model") {
                        KeyValues(rows: [("this set implies", "ef1rm \(Shown.number(implied.rounded(), machine: machine))")])
                    }
                }

                if let note = set.note, !note.isEmpty {
                    ReadingCard("note") {
                        Text(note).font(S.font(size: S.body - 1, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: S.corner)
                .fill(S.bg).overlay(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.09))))
            .padding(S.gap)
            .contentShape(Rectangle())
            .onTapGesture {}
        }
        .scrollIndicators(.hidden)
        .background(Color.black.opacity(0.45).ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }

    private var when: String {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d, h:mm a"
        return f.string(from: set.at).lowercased()
    }

    private func tiles(_ reading: LiftReading?) -> [(value: String, label: String)] {
        var out: [(value: String, label: String)] = []
        if let rest = set.restLabel { out.append((rest, "rest before")) }
        if let d = set.durationS { out.append((briefTime(d), "under load")) }
        if let d = set.durationS, set.reps > 0 {
            out.append((String(format: "%.1fs", Double(d) / Double(set.reps)), "per rep"))
        }
        if set.unit == .lb, set.weight > 0 {
            out.append((Shown.number(set.weight * Double(set.reps), machine: set.exercise.machine), "moved"))
        }
        return out
    }
}
