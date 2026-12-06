import SwiftUI
import TallyKit
#if canImport(UIKit)
import UIKit
#endif

/// THE LIST OF EXERCISES, AND THE ONLY ONE.
///
/// The idle screen and the plan editor are the same list asked two questions -
/// what is the day, and what is left of it - and for a while they were two
/// implementations of it. Worse than duplication: the editor was still built on
/// `List` + `.onMove` + `editMode`, which is exactly the approach the idle
/// screen ABANDONED after about a quarter of drags went to the scroll view
/// instead of to the reorder. So the screen reached mid-session, in a gym, with
/// one hand, had the worse of the two drags.
///
/// Everything the reorder learned the hard way lives here once. The short
/// version, because each line of it cost a session:
///
/// - **One gesture, on a lane drawn over the whole list**, outside the
///   scrolling content, which therefore never moves and never rebuilds. A
///   gesture attached to a row is cancelled when the reorder rebuilds that row.
/// - **`highPriorityGesture`**, or the scroll view wins some of the time, which
///   reads as flakiness rather than as a bug.
/// - **One named coordinate space**, because the rows report where they are and
///   the gesture reports where the finger is, and those two get subtracted.
/// - **The target is measured from where the drag STARTED**, so it only ever
///   grows with the finger and half a row is a safe threshold.
/// - **The carried row is a COPY drawn over the list**, leaving a hole. A row
///   offset in place has to agree with the layout to the point, and never does.
///
/// WHAT THE CALLER OWNS is where the rows live and what a move means. The idle
/// screen's rows are machine state and its callbacks are transitions; the
/// editor's are local `@State` it discards on cancel. Neither difference
/// reaches the gesture.
extension PlanList where Footer == EmptyView {
    /// No footer: the plan editor.
    init(rows: [PlanItem], done: [DayLine] = [], logged: [String: Int] = [:],
         toggle: @escaping (Int) -> Void,
         move: @escaping (IndexSet, Int) -> Void) {
        self.init(rows: rows, done: done, logged: logged, toggle: toggle, move: move,
                  footer: { EmptyView() })
    }
}

struct PlanList<Footer: View>: View {
    let rows: [PlanItem]
    /// ALREADY LIFTED, DRAWN IN THE SAME LIST. His words: "i want done
    /// exercises to show in the same list".
    ///
    /// They were a separate block above it, which said they were a different
    /// kind of thing - and they are not. They are the same day, earlier. In one
    /// list the day reads top to bottom as a single sequence of what happened
    /// and what is left, which is how he is actually reading it when he stops
    /// halfway through to re-plan.
    ///
    /// They are not draggable and not toggleable. That is not a rule this list
    /// enforces so much as a fact about them: a set is recorded, and the way to
    /// change a recorded set is to correct it where it is shown.
    var done: [DayLine] = []
    /// Sets already logged today, by machine: drawn as a small count on the
    /// row, so a row can be dragged anywhere and still say it has happened.
    var logged: [String: Int] = [:]
    let toggle: (Int) -> Void
    let move: (IndexSet, Int) -> Void
    /// Drawn after the last row, inside the scroll. The idle screen puts
    /// `new exercise` here, where a new row would land. It sits under the
    /// handle lane like everything else, so keep it clear of the trailing edge.
    @ViewBuilder var footer: () -> Footer

    /// WHICH EXERCISE the finger is carrying, not which slot. The rows
    /// re-partition after every move - included first, excluded after - so a row
    /// does not always land where the arithmetic put it, and an index held
    /// across a move starts naming whichever row took that slot.
    @State private var carried: Exercise?
    /// Where the carried row started, where the finger touched down, and how far
    /// it has gone since. Every step is measured against these three.
    @State private var dragOrigin = 0
    @State private var dragAnchor: CGFloat = 0
    @State private var dragTravel: CGFloat = 0
    /// Measured rather than assumed: one row's height is the whole unit of this
    /// gesture, and the row is sized by its own font and padding.
    @State private var rowHeight: CGFloat = 0
    /// The middle of every row, in the list's own space. How a touch becomes a
    /// row, and how the pitch is worked out.
    ///
    /// DONE ROWS REPORT THEIRS TOO, under negative keys. They have to: the lane
    /// covers the whole list, so a finger landing on a done row has to find
    /// SOMETHING nearest to it, and without them the nearest thing is the first
    /// draggable row - which would pick that row up from a touch nowhere near
    /// it. A negative answer is refused, which is the honest outcome.
    @State private var rowMids: [Int: CGFloat] = [:]
    /// The distance from one row to the next, taken as the drag starts. It is
    /// not quite a row's measured height, and the gap between two middles is the
    /// number the layout actually used.
    @State private var dragPitch: CGFloat = 0
    /// Where the top of the carried row was when the finger landed on it.
    @State private var dragTop: CGFloat = 0

    /// The name of the list's own coordinate space. Everything the drag measures
    /// is measured in it.
    private static var space: String { "planlist" }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(done.enumerated()), id: \.element.machine) { index, line in
                    DoneRow(line: line)
                        .background(mids(for: -(index + 1)))
                }
                ForEach(Array(rows.enumerated()),
                        id: \.element.config.exercise) { index, row in
                    PlanRow(row: row,
                            position: position(of: index),
                            carried: carried == row.config.exercise,
                            logged: logged[row.config.exercise.machine] ?? 0,
                            toggle: { toggle(index) })
                        // ONE ROW'S HEIGHT IS THE UNIT OF THE GESTURE, so it is
                        // measured off the rows themselves rather than guessed
                        // from the font.
                        .background(mids(for: index, reportHeight: true))
                        // THE CARRIED ROW IS NOT DRAWN HERE. It leaves a hole,
                        // which is where it will land, and the copy that follows
                        // the finger is drawn over the list - see `floating`.
                        .opacity(carried == row.config.exercise ? 0 : 1)
                }
                footer()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onPreferenceChange(RowHeight.self) { rowHeight = $0 }
            .onPreferenceChange(RowMids.self) { rowMids = $0 }
        }
        // Nothing scrolls while a row is carried: the gesture on the lane
        // already wins the touch, and this stops the list drifting under a drag
        // that runs past its ends.
        .scrollDisabled(carried != nil)
        .overlay(alignment: .top) { floating }
        .overlay(alignment: .trailing) { handleLane }
        // ONE SPACE FOR BOTH HALVES OF THE SUM. Against `.global` the answer was
        // out by a screenful of header and a touch picked up the row six below
        // the one under it.
        .coordinateSpace(name: Self.space)
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }

    /// Where this row sits, reported up, and how tall it is when it is one of
    /// the rows a step is measured in.
    private func mids(for key: Int, reportHeight: Bool = false) -> some View {
        GeometryReader { box in
            Color.clear
                .preference(key: RowHeight.self,
                            value: reportHeight ? box.size.height : 0)
                // WHERE IT SITS, said by the row itself. Working it out from a
                // top and a height was off by one - dragging the second row
                // picked up the first - and the arithmetic was never worth
                // defending.
                .preference(key: RowMids.self,
                            value: [key: box.frame(in: .named(Self.space)).midY])
        }
    }

    /// THE CARRIED ROW IS A COPY, DRAWN OVER THE LIST AND PLACED BY THE FINGER.
    ///
    /// It used to be the row itself, offset by the travel less whatever the
    /// swaps had accounted for. That compensation has to agree with the layout
    /// to the point and never quite did. A copy placed at the hole has nothing
    /// to agree with: the list can shuffle however it likes underneath.
    @ViewBuilder private var floating: some View {
        if let carried,
           let slot = slot(of: carried),
           rows.indices.contains(slot) {
            PlanRow(row: rows[slot],
                    position: position(of: slot),
                    carried: true,
                    logged: logged[rows[slot].config.exercise.machine] ?? 0,
                    toggle: {})
                .frame(height: dragPitch)
                // MAGNETISED TO THE HOLE, at the hole's own reported position
                // rather than at a multiple of the pitch from where the drag
                // started. Counting rows off a starting point is right to within
                // a point or two and wrong by one to five.
                .offset(y: (rowMids[slot] ?? dragTop + dragPitch / 2) - dragPitch / 2)
        }
    }

    /// ONE GESTURE, ON A LANE THAT NEVER MOVES.
    ///
    /// The rows draw their own handle glyphs; this strip owns the touch for all
    /// of them and works out which row came up under the finger. Zero minimum
    /// distance, because a reorder that waits for travel spends that travel
    /// deciding whether it is a reorder.
    private var handleLane: some View {
        Color.clear
            .frame(width: PlanRow.lane)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { carry(to: $0.location.y) }
                    .onEnded { _ in drop() })
    }

    /// THE REORDER HAPPENS DURING THE DRAG, not at the end of it, so the list is
    /// always in the order it looks like it is in and letting go is not a
    /// commit.
    ///
    /// THE TARGET IS COMPUTED FROM WHERE THE ROW STARTED. Measuring the next
    /// step against the CURRENT slot is what made half a row unusable: the swap
    /// happens at half a row, which leaves the row half a row short of its new
    /// slot, which reads as half a row backwards and swaps it straight back.
    /// Against the original slot the target only ever grows with the travel, so
    /// it cannot argue with itself.
    private func carry(to finger: CGFloat) {
        if carried == nil {
            guard rowHeight > 0,
                  let under = rowMids
                    .min(by: { abs($0.value - finger) < abs($1.value - finger) })?.key,
                  // A DONE ROW IS NOT PICKED UP. It reported a negative key
                  // precisely so that landing on one is an answer rather than a
                  // near miss onto the first real row.
                  under >= 0,
                  rows.indices.contains(under),
                  // ON A ROW, not merely nearest one. Below the last row is the
                  // footer, and a touch there picking up the last row would be
                  // a drag nobody asked for.
                  abs((rowMids[under] ?? 0) - finger) <= rowHeight / 2 else { return }
            carried = rows[under].config.exercise
            dragOrigin = under
            dragAnchor = finger
            dragPitch = pitch
            dragTop = (rowMids[under] ?? 0) - pitch / 2
        }
        // FROM AN ANCHOR THIS VIEW HOLDS, not from the gesture's own
        // translation. A rebuild starts a fresh gesture whose translation counts
        // from zero, so the travel collapsed while the slot had already changed.
        // The finger's position on the SCREEN does not care that the view under
        // it was rebuilt.
        dragTravel = finger - dragAnchor
        guard let carried, dragPitch > 0, let from = slot(of: carried) else { return }

        let wanted = dragOrigin + Int((dragTravel / dragPitch).rounded())
        let to = max(0, min(rows.count - 1, wanted))
        guard to != from else { return }

        withAnimation(.easeInOut(duration: 0.15)) {
            // CROSSING THE LINE CHANGES WHAT THE ROW IS. See `cross`.
            cross(from: from, to: to)
            // `move` takes the List's own offsets, where moving DOWN means the
            // gap after the target rather than the target itself.
            if let now = slot(of: carried) {
                move(IndexSet(integer: now), to > now ? to + 1 : to)
            }
        }
        // A row that bounced back did not move, and says nothing.
        guard slot(of: carried) != from else { return }
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    /// DRAGGING A ROW PAST THE LINE SWITCHES IT, both ways.
    ///
    /// The included rows are the top of the list and the excluded ones the
    /// bottom, so the boundary is already on the screen - nothing to learn and
    /// nothing new to draw. It flips only on a REAL crossing, so a row nudged to
    /// the end of the live block stays live; that hysteresis is what keeps the
    /// last row of either group draggable.
    private func cross(from: Int, to: Int) {
        guard rows.indices.contains(from) else { return }
        let held = rows[from]
        let live = rows.enumerated()
            .filter { $0.offset != from && $0.element.included }.count
        guard held.included ? to > live : to < live else { return }
        toggle(from)
    }

    /// The step between two neighbouring rows, straight off the layout.
    ///
    /// DRAGGABLE ROWS ONLY. With done rows in the same list their middles are in
    /// `rowMids` too, and a pitch averaged across both blocks is a number that
    /// describes neither - done rows are a different height.
    private var pitch: CGFloat {
        let stacked = rowMids.filter { $0.key >= 0 }.sorted { $0.key < $1.key }.map(\.value)
        guard stacked.count > 1 else { return rowHeight }
        return (stacked[stacked.count - 1] - stacked[0]) / CGFloat(stacked.count - 1)
    }

    private func drop() {
        withAnimation(.easeOut(duration: 0.15)) {
            carried = nil
            dragTravel = 0
        }
    }

    private func slot(of exercise: Exercise) -> Int? {
        rows.firstIndex { $0.config.exercise == exercise }
    }

    /// Which number this row is in what is LEFT, or nil when it is excluded.
    /// Counting only included rows is what makes "1" mean what comes next.
    private func position(of index: Int) -> Int? {
        guard rows.indices.contains(index), rows[index].included else { return nil }
        return rows.prefix(index + 1).filter(\.included).count
    }
}

/// One exercise. Its number in the day, its icon, its name.
///
/// An excluded row is dimmed rather than removed, so the full menu for the day
/// is always visible and putting something back is the same gesture as taking it
/// out.
struct PlanRow: View {
    @EnvironmentObject private var store: Store
    let row: PlanItem
    let position: Int?
    let carried: Bool
    var logged = 0
    let toggle: () -> Void

    /// The width of the handle's lane. His words were "it needs to be big, way
    /// bigger than hamburger menu", and this is the whole point of the rewrite:
    /// the system control's hit area is whatever it is, this one is 64 points of
    /// row edge to edge and can be aimed at without looking.
    static let lane: CGFloat = 48

    /// The width of the position column. Shared with `DoneRow` so the icons
    /// below and above the line sit in one column - they are one list now, and
    /// two columns a few points apart reads as a mistake rather than as a
    /// distinction.
    static let numbers: CGFloat = 22

    var body: some View {
        HStack(spacing: 0) {
            // NOT A BUTTON, for the reason the day cards are not: a Button
            // claims the touch as soon as it lands. The tap area ends where the
            // lane begins, so the two do not overlap at all.
            HStack(spacing: 10) {
                // WIDE ENOUGH FOR TWO DIGITS. It was 18, which fits one: a day
                // long enough to reach ten broke the `0` onto a second line, and
                // that is not only ugly - a taller row is a row of a different
                // height, which is the one thing this list cannot have, because
                // the drag counts in row heights. `lineLimit` is the guard that
                // says so; the width is what keeps it from having to truncate.
                //
                // Two is all it will ever need. The longest day in the constant
                // is fourteen exercises.
                Text(position.map(String.init) ?? "-")
                    .font(S.font(size: S.small, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: PlanRow.numbers, alignment: .leading)
                    .foregroundStyle(position == 1 ? S.live : S.dim)
                // A SQUARE, not just a width. A symbol is as tall as it is - a
                // barbell and a figure are not the same height - so an icon left
                // to its own height made every row a different height.
                ExerciseIcon(row.config.exercise.machine, size: 26)
                    .frame(width: 28, height: 26)
                // ONE LINE. `captains chair knee raise` wrapped and took two,
                // which breaks the invariant the square icon above exists to
                // protect: the rows are a block, of one height. Here that height
                // is also a NUMBER - the pitch the drag counts in - so a single
                // tall row puts every target below it out by a fraction of a row
                // and the reorder starts missing.
                Text(row.config.exercise.machine)
                    .font(S.font(size: S.body, weight: row.included ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                // SETS ALREADY LOGGED TODAY, the count and nothing else (his ask,
                // 2026-10-11), in the live green, before the last top set.
                if logged > 0 {
                    Text("\(logged) \(logged == 1 ? "set" : "sets")")
                        .font(S.font(size: S.small, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(S.live)
                }
                // THE LAST TOP SET, dim, at the end of the row (redesign,
                // 2026-10-11). This screen once carried the weight each row was
                // PROPOSING and that was taken off, because a proposal is only
                // right by coincidence. This is the other kind of number: what
                // he actually lifted last time, at this gym, which is a fact.
                // Small type, one line, so the row keeps its height.
                if let top = store.progression(of: row.config.exercise, limit: 1).last {
                    Text(top.label)
                        .font(S.font(size: S.small, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(S.dim)
                }
            }
            .padding(.leading, S.gap)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(row.included ? S.fg : (carried ? S.dim : S.rule))
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)

            // THE GLYPH ONLY. The gesture that goes with it belongs to the list,
            // not to this row - see `PlanList.handleLane`. WIDTH ONLY: claiming
            // `maxHeight: .infinity` was harmless in the stack, where a row is
            // proposed no height, and made the floating copy - drawn in an
            // overlay, which proposes the whole list's height - the size of the
            // screen.
            Image(systemName: "line.3.horizontal")
                .font(S.font(size: S.body))
                .foregroundStyle(carried ? S.fg : S.dim)
                .frame(width: PlanRow.lane)
        }
        // TEN. Six was what the row had under the List, where the List's own
        // padding was stacked on top of it; with that gone the row had to carry
        // the whole height itself, and six alone reads as cramped.
        .padding(.vertical, S.rowPad)
        // HELD IS ITS OWN TONE, brighter than the row would be otherwise - a row
        // in the hand should look picked up while everything shuffles around it,
        // and there are no shadows in this app to lift it with. But held is not
        // a third state: a row carried below the line is OFF, and it says so
        // while it is still in the hand, so the drop is never news.
        .background(Rectangle().fill(S.fg.opacity(
            carried ? (row.included ? 0.24 : 0.08) : (row.included ? 0.10 : 0.02))))
        // Opaque, so the rows it passes over do not read through it.
        .background(Rectangle().fill(carried ? S.bg : .clear))
    }
}

/// AN EXERCISE THAT IS ALREADY DONE, in the same list as the ones that are not.
///
/// It is the same row, minus everything that implies it can change: no handle in
/// the lane, no tap, and a check where the position number goes - the number
/// answers "what is next", and nothing about a finished exercise is next.
///
/// WHAT IT GAINS IS THE SETS. A name he had just lifted told him nothing he did
/// not know; what makes the past worth room on this screen is what the sets came
/// to. `LiftSet.label` and nothing else, because its own comment says it is the
/// one place that format is decided.
private struct DoneRow: View {
    let line: DayLine

    var body: some View {
        HStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "checkmark")
                    .font(S.font(size: S.small, weight: .bold))
                    .frame(width: PlanRow.numbers, alignment: .leading)
                    .foregroundStyle(S.dim)
                ExerciseIcon(line.machine, size: 26)
                    .frame(width: 28, height: 26)
                Text(line.machine)
                    .font(S.font(size: S.body))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(line.sets.map(\.label).joined(separator: "  "))
                    .font(S.font(size: S.small))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(S.dim)
            }
            .padding(.leading, S.gap)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(S.fg)

            // THE LANE IS EMPTY HERE, not narrowed. The handles below it have to
            // stay in one column, so the space is kept and only the glyph is
            // dropped - which is also what says this row cannot be dragged.
            Color.clear.frame(width: PlanRow.lane)
        }
        .padding(.vertical, S.rowPad)
        .background(Rectangle().fill(S.fg.opacity(0.10)))
    }
}

/// Where every row's middle is, reported up so a finger's position can be turned
/// into the row it came down on.
private struct RowMids: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, later in later }
    }
}

/// One row's height, reported up so the drag knows what a step is.
private struct RowHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
