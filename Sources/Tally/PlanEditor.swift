import SwiftUI
import TallyKit

/// CHANGE THE REST OF THE DAY, WITHOUT ENDING IT.
///
/// His framing was the moment rather than the feature: halfway through, swap
/// something in, out or around. The idle screen decides the day, but a day only
/// survives a busy gym if it can be re-decided - a taken machine should cost a
/// reorder, not a session.
///
/// SAME GESTURES AS THE IDLE SCREEN, deliberately. Tap a row to include or
/// exclude it, drag to reorder, and the first included row is what comes next.
/// There is nothing new to learn here because it is the same list, scoped to
/// what has not happened yet.
///
/// IT IS LITERALLY THE SAME LIST. `PlanList` is shared with the idle screen, so
/// the tap, the drag, the lane, the crossing rule and the row are one
/// implementation rather than two that resemble each other. They did not
/// resemble each other for long: this screen was still built on `List` +
/// `.onMove` + `editMode`, which the idle screen had already abandoned for
/// losing about a quarter of its drags to the scroll view - so the screen used
/// mid-session, in a gym, one-handed, had the worse of the two drags.
///
/// WHAT IS ALREADY DONE IS IN THE LIST TOO, at the top, locked. It was a
/// separate block above it, which said it was a different kind of thing; it is
/// not, it is the same day, earlier. One list reads top to bottom as one
/// sequence of what happened and what is left, which is how he is reading it
/// when he stops halfway through to re-plan.
struct PlanEditor: View {
    @EnvironmentObject private var store: Store
    let close: () -> Void

    /// The editable half, seeded once from the session and edited locally so a
    /// half-finished reorder never lands in the document.
    @State private var rows: [PlanItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: S.gap) {
            // NO TITLE (2026-10-11): the session screen and idle lost theirs;
            // the list and `cancel` / `save` say what this is.
            FirstTime("plan", FirstTime.text["plan"]!)

            // THE WHOLE DAY, ONE LIST, ALL OF IT DRAGGABLE (his ask, 2026-10-11:
            // "allow reordering past exercises too"). Done exercises are rows
            // like the rest, with their set count on them; they cannot be
            // switched off, since a recorded set cannot leave the day.
            PlanList(rows: rows,
                     logged: logged,
                     toggle: toggle,
                     move: { from, to in
                         rows.move(fromOffsets: from, toOffset: to)
                         rows = settle(rows)
                     })

            // THE SAME BUTTON EVERY OTHER SCREEN ENDS WITH. These were a pair of
            // hand-built square cells with a hairline around them, which made
            // the one screen reached from the menu the one screen whose footer
            // was a different object - square where `back` and `start` are
            // rounded, hairlined where nothing else is. `BigButton` already
            // carries the shape, the weight and the press behaviour, so this is
            // one less thing that can drift.
            HStack(spacing: S.gap) {
                BigButton("cancel", icon: "xmark", compact: true, action: close)
                BigButton("save", icon: "checkmark", compact: true) {
                    store.editPlan(rows.filter(\.included).map(\.config.exercise), wholeDay: true)
                    close()
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear(perform: seed)
    }

    private var current: String? { store.state.config?.exercise.machine }

    /// Whether the machine can be pointed at a different exercise right now.
    /// True in READY and RESTING, which are the same state and both mean "not
    /// mid-set"; false once a set is running or its questions are open.
    private var canRetarget: Bool {
        if case .ready = store.state { return true }
        return false
    }

    /// What is left of the plan, in order, then everything else for this split
    /// switched off - so swapping something IN is the same tap as putting one
    /// back on the idle screen.
    private func seed() {
        guard let session = store.openSession else { return }
        // The whole day in its plan order, then anything lifted that the plan
        // does not name.
        var remaining = session.plan ?? []
        for exercise in store.doneExercises where !remaining.contains(where: { $0.machine == exercise.machine }) {
            remaining.append(exercise)
        }
        let menu = Store.menu(for: session.split, gym: session.gym, from: store.doc)

        var built: [PlanItem] = remaining.map { exercise in
            let known = menu.first { $0.config.exercise.machine == exercise.machine }
            return PlanItem(
                config: known?.config
                    ?? SetConfig(exercise: exercise, weight: 0, unit: .lb),
                included: true)
        }
        for item in menu where !built.contains(where: {
            $0.config.exercise.machine == item.config.exercise.machine
        }) {
            built.append(PlanItem(config: item.config, included: false))
        }
        rows = built
    }

    private func toggle(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        // THE CURRENT EXERCISE CAN BE SWAPPED OUT NOW, as long as nothing has
        // been lifted on it. It used to be refused outright, which was the right
        // rule for the wrong reason: `Plan.next` finds the next exercise by
        // locating the current one, so removing it stranded `skip to next`.
        //
        // But an exercise with no sets on it has not happened. Walking up to a
        // taken machine and swapping it for the next one is the exact moment
        // this screen was built for, and refusing it made the screen useless in
        // half the cases it exists for. `Store.editPlan` moves the machine onto
        // whatever leads the new plan, so nothing is stranded.
        //
        // The other half needs no rule at all: once a set is recorded the
        // exercise is in `doneExercises`, which puts it above in DONE and out of
        // this list entirely. Past is past, and it is not reachable from here.
        //
        // Never leave nothing to come, though. `skip to next` past an empty plan
        // has nowhere to go.
        //
        // And not in the MIDDLE of a set. A set that is running, or one waiting
        // on its reps or its feel, is about the exercise it started on; moving
        // the machine underneath it would file the answer against the wrong
        // name. Refused only here, where it is genuinely unsafe.
        if rows[index].config.exercise.machine == current, !canRetarget { return }
        // Logged today: it has happened, and stays in the day.
        if rows[index].included, (logged[rows[index].config.exercise.machine] ?? 0) > 0 { return }
        if rows[index].included, rows.filter(\.included).count == 1 { return }
        rows[index].included.toggle()
        rows = settle(rows)
    }

    /// `Store.settle`, not a copy of it. This screen had its own, identical,
    /// line for line - and the partition is a RULE about what the list means
    /// (included first, excluded after, each group keeping its order), so two
    /// of them is two places for that rule to drift.
    private func settle(_ plan: [PlanItem]) -> [PlanItem] { Store.settle(plan) }

    /// Today's set count per machine.
    private var logged: [String: Int] {
        guard let session = store.openSession else { return [:] }
        return store.breakdown(of: session).reduce(into: [:]) { $0[$1.machine] = $1.sets.count }
    }
}
