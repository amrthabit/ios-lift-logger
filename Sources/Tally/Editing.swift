import SwiftUI
import TallyKit

/// THE CONTROLS THAT CHANGE A NUMBER, shared by every screen that changes one.
///
/// There are three of them now - the weight before a set, a set being corrected
/// on the session screen, and a set being corrected or added on a past day -
/// and they were drifting apart a row at a time. One file, so a stepper is a
/// stepper wherever it turns up.

/// A stepper button that KEEPS GOING while held, and speeds up as it does.
///
/// A ramp is 95 to 155, which is twelve presses at 5lb. Tapping twelve times
/// between sets is the kind of thing that makes an app stop getting used, so a
/// hold covers the distance and the taps stay for the last adjustment.
///
/// NOT A `Button`. A Button consumes the press and only reports the release, so
/// there is no "still held" to repeat on. This is a plain surface with a
/// zero-distance drag on it, which reports the press down and the lift as two
/// separate events - the same trick a system stepper uses.
/// ONE HEIGHT FOR EVERY ROW OF THE EDITOR. The feel marks are 11 points tall
/// and a line of 17pt type is about twice that, so padding alone gave the three
/// rows three heights. A row is a row; the content inside it is what differs.
let editorRow: CGFloat = 40

struct HoldCell: View {
    let title: String
    /// Smaller, for the editors that hang off a row rather than owning the
    /// screen. Same control doing the same job in a smaller place.
    var compact = false
    let action: () -> Void

    @State private var held = false
    @State private var repeater: Task<Void, Never>?

    init(_ title: String, compact: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.compact = compact
        self.action = action
    }

    var body: some View {
        Text(title)
            .font(S.font(size: S.body, weight: .semibold))
            // Filled to the row's height rather than padded to its own, so the
            // surface is the row and not a shape floating in one.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, compact ? 0 : S.gap)
            .background(Rectangle().fill(S.fg.opacity(held ? 0.22 : 0.08)))
            .frosted(0)
            .foregroundStyle(S.fg)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    // Fires repeatedly as the finger moves, so the guard is what
                    // makes press-down happen exactly once.
                    .onChanged { _ in if !held { held = true; begin() } }
                    .onEnded { _ in end() }
            )
            .onDisappear(perform: end)
    }

    private func begin() {
        action()
        repeater = Task { @MainActor in
            // A deliberate pause before repeating, so an ordinary tap is one
            // press and not two.
            guard await pause(for: .milliseconds(450)) else { return }
            var gap = Duration.milliseconds(140)
            while !Task.isCancelled {
                action()
                guard await pause(for: gap) else { return }
                // Accelerate to a floor. Held down, 95 to 155 takes about a
                // second and a half; the floor stops it becoming unaimable.
                gap = max(.milliseconds(45), gap - .milliseconds(12))
            }
        }
    }

    /// Sleep, reporting whether it finished rather than being cancelled.
    private func pause(for duration: Duration) async -> Bool {
        do { try await Task.sleep(for: duration); return true } catch { return false }
    }

    private func end() {
        repeater?.cancel()
        repeater = nil
        held = false
    }
}

/// A NUMBER BETWEEN A MINUS AND A PLUS, AND NOTHING ELSE.
///
/// It had a word beside it - `weight`, `reps` - and the words were both too
/// long for the space and unnecessary in it: **the value says what it is**.
/// `145 lb` is a weight, `8 reps` is a rep count, and a row of tally marks is a
/// feel. Dropping the labels gave the control back the width they were taking,
/// which is the same fix twice: the buttons are now big enough to hit without
/// aiming, which is what they are for.
struct ValueStepper: View {
    /// What the box says, unit included. See the note above.
    let value: String
    let down: () -> Void
    let up: () -> Void
    /// Tapping the NUMBER, where there is something to do with it: on a
    /// pounds weight, flip that exercise between lb and kg (2026-10-07). An
    /// `onTapGesture` and not a Button, because the cells either side hold.
    var tap: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 1) {
            HoldCell("-", compact: true, action: down)
            Text(value)
                .font(S.font(size: S.body, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Rectangle().fill(S.fg.opacity(0.03)))
                .frosted(0)
                .contentShape(Rectangle())
                .onTapGesture { tap?() }
            HoldCell("+", compact: true, action: up)
        }
        .frame(height: editorRow)
        .clipShape(RoundedRectangle(cornerRadius: S.cornerSmall))
    }
}

/// THE FIVE FEELS, AS MARKS. No word beside them, for the same reason the
/// stepper has none: five tallies in a row, ordered and coloured, are not a
/// thing that needs to be told what it is.
struct FeelPicker: View {
    let chosen: Feel?
    let pick: (Feel) -> Void

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Feel.allCases, id: \.self) { feel in
                FeelMark(feel, centred: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Rectangle().fill(
                        S.fg.opacity(chosen == feel ? 0.22 : 0.06)))
                    .frosted(0)
                    .contentShape(Rectangle())
                    .onTapGesture { pick(feel) }
            }
        }
        .frame(height: editorRow)
        .clipShape(RoundedRectangle(cornerRadius: S.cornerSmall))
    }
}

/// REOPENING A SET THAT IS ALREADY WRITTEN DOWN.
///
/// The three things he can be wrong about are the three things he typed: the
/// weight, the reps and how it went. Everything else on the row was measured -
/// the rest, the time under load, the moment it ended - and those are the facts
/// this app exists to collect for free, so a hand-corrected one would be worth
/// less than a gap.
///
/// IT WRITES AS HE PRESSES. There is no save: the star appears the instant the
/// number changes, which is the confirmation, and a set already on the screen
/// being corrected in place is not a thing to commit to. Closing the row is
/// just closing the row.
struct SetEditor: View {
    @EnvironmentObject private var store: Store
    let set: LiftSet
    /// How far to indent, so the editor hangs off the row it belongs to rather
    /// than reading as a new block. The session stack indents past its number
    /// column; a day card has no such column.
    var indent: CGFloat = 0
    let commit: (Double?, Int?, Feel?) -> Void

    var body: some View {
        VStack(spacing: 2) {
            if set.unit != .bodyweight {
                ValueStepper(
                    value: withUnit(set.weight, set.unit, machine: set.exercise.machine),
                    down: { commit(max(0, set.weight - step(up: false)), nil, nil) },
                    up: { commit(set.weight + step(up: true), nil, nil) },
                    tap: set.unit == .lb ? { store.toggleKg(set.exercise.machine) } : nil)
            }
            ValueStepper(
                value: "\(set.reps) reps",
                down: { commit(nil, max(1, set.reps - 1), nil) },
                up: { commit(nil, set.reps + 1, nil) })
            FeelPicker(chosen: set.feel) { commit(nil, nil, $0) }
        }
        .padding(.leading, indent)
        .padding(.top, 3)
        .padding(.bottom, 4)
    }

    /// THE SAME LADDER THE LIVE STEPPER CLIMBS, from the same place. This had
    /// its own copy and the copy left out the direction rule, so a press up from
    /// 20 moved 2.5 instead of 5 and every weight above it sat half a step off
    /// the grid the plates are on.
    private func step(up: Bool) -> Double {
        abs(Shown.next(from: set.weight, unit: set.unit, machine: set.exercise.machine, up: up)
            - set.weight)
    }
}

/// A weight WITH ITS UNIT, because the box it sits in no longer has a label.
///
/// `LiftSet.weightLabel` deliberately carries no unit - it is what a log LINE
/// uses, where `100 lbx8` would be wrong - so a control that has to say what
/// the number is needs its own spelling.
func withUnit(_ weight: Double, _ unit: TallyKit.Unit, machine: String? = nil) -> String {
    switch unit {
    case .bodyweight: return "bodyweight"
    case .platesPerSide: return "\(weightText(weight))/side"
    case .lb:
        guard let machine else { return "\(weightText(weight)) lb" }
        return "\(Shown.number(weight, machine: machine)) \(Shown.suffix(machine))"
    }
}
