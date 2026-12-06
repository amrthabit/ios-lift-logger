import SwiftUI
import TallyKit
import UIKit
import UniformTypeIdentifiers

/// EVERY FINISHED DAY, on its own screen.
///
/// This used to be four rows at the bottom of the idle screen, and it stopped
/// working the moment the health record was backfilled: eleven days of real
/// history turned the place where the next day gets DECIDED into a place where
/// the last days get READ, and the two are different jobs. So history moved out
/// and the idle screen kept one line pointing at it.
///
/// NOT A MACHINE STATE. The machine still has six, and reading history is not
/// one of them: nothing here changes what the next set will be, and a seventh
/// state would have to be legal from idle and illegal from everywhere else for
/// no reason. It is view state on the idle screen, which is the only place that
/// can open it.
///
/// A day is COLLAPSED to one line until it is tapped, and open it shows one line
/// per exercise with every set on it. That is the whole point of a separate
/// screen: there is room to show the sets rather than a count of them.
/// The CSV as something the share sheet can hand on as a FILE, named, rather
/// than as a wall of pasted text.
struct CSVExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { export in
            Data(export.text.utf8)
        }
        .suggestedFileName("tally.csv")
    }
}

struct RecentScreen: View {
    @EnvironmentObject private var store: Store
    let close: () -> Void

    /// The day opened into its own session screen. A tap on a day opens THIS, not
    /// the in-place unfold it used to (his ask, 2026-10-11): the day read in full
    /// is the session screen, one page whether it ended just now or last month.
    @State private var openDay: Session?
    /// The calendar's scroll, kept while a day is open (his ask, 2026-10-11).
    @State private var calendarTop: Date?

    var body: some View {
        if let day = openDay {
            SessionScreen(session: day) {
                withAnimation(.easeInOut(duration: 0.18)) { openDay = nil }
            }
            .transition(.opacity)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: S.gap) {
            header
            // THE CALENDAR IS THE WHOLE SCREEN (his ask, 2026-10-11: "calendar
            // should be only view"). The list of day cards it replaced is gone;
            // a day is opened from its cell, into the session screen, which is
            // where a day is read in full anyway.
            FirstTime("recents", FirstTime.text["recents"]!)
            CalendarCard(sessions: store.recentDays, top: $calendarTop) { day in
                withAnimation(.easeInOut(duration: 0.18)) { openDay = day }
            }
            .frame(maxHeight: .infinity)

            // A THUMB TARGET, not a link. It sits at the bottom of a screen he
            // reaches one-handed between sets, and it was a text-height strip -
            // the smallest thing on a screen made of large soft cards. Three
            // times the padding puts it where the thumb already is.
            //
            // Same 6pt corner as the day cards: it is the last surface in the
            // same stack and a square one among rounded ones reads as belonging
            // to a different screen. No border, for the same reason they have
            // none.
            BigButton("back", icon: "chevron.left", action: close)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The title, and nothing under it. The counts and the "tap one to open it"
    /// were a caption explaining a list that is right there and already says how
    /// many days it has.
    private var header: some View {
        // CENTRED ON THE TITLE, like the idle header (2026-10-07): on the
        // 34pt baseline the small pill sat below the title's middle.
        HStack(alignment: .center) {
            Text("RECENTS")
                .font(S.font(size: S.title, weight: .black))
            Spacer()
            // THE CSV MOVED to the idle screen's `more` (2026-10-11), beside
            // RECENTS, where the log is exported from.
        }
    }
}

/// LIGHT ZEBRA, alternating by exercise.
///
/// An exercise is a title and then a wrapping run of pills, so where one ends and
/// the next begins was carried only by a little vertical space - and on a day
/// where a run wraps to two lines, that space stops being a reliable signal. A
/// faint band is a boundary that survives the wrap.
///
/// Barely there on purpose: it separates, it does not label. Every other tint in
/// this app means something, and this one must not look like it does.
func stripe(_ index: Int) -> Color {
    index.isMultiple(of: 2) ? S.fg.opacity(0.04) : .clear
}

/// One exercise: its name, then its sets and rests as a time axis.
///
/// SPLIT IN TWO because the lead is drawn across the fold - its title is the last
/// line of a closed card and its pills are the first thing revealed - while every
/// other exercise is drawn whole. Shared by the card and the spotlight, so a day
/// cannot look like two different days depending on how it was opened.
struct ExerciseTitle: View {
    let line: DayLine

    var body: some View {
        HStack(spacing: 8) {
            ExerciseIcon(line.machine, size: 20)
                .frame(width: 22)
            Text(line.machine)
                .font(S.font(size: S.small, weight: .semibold))
            Spacer()
        }
    }
}

struct ExercisePills: View {
    @EnvironmentObject private var store: Store
    let line: DayLine
    /// TAPPING A SET OPENS IT. Nil on the spotlight, which is a picture of a
    /// day rather than a way into it, so the same row is read-only there.
    var edit: ((LiftSet) -> Void)?

    var body: some View {
        // ONCE PER EXERCISE, not once per pill. It is a pass over every set in
        // the document, and the answer is the same for every rest on this line.
        // THE SESSION CARD'S ROW (his ask, 2026-10-11): `135x8 ||| 2:10
        // 140x8 |||`, one line scrolling sideways from the newest, the same
        // pills and rests the exercise card shows mid-session - so a day read
        // back looks like the day as it was logged. It was a wrapping row of
        // time-scaled pills. A star still marks anything typed.
        SetStrip(count: line.sets.count, phase: "", guarded: false, bleed: false) {
            ForEach(Array(line.sets.enumerated()), id: \.element.id) { index, set in
                if index > 0, let rest = set.restS {
                    RestPill(text: clockText(rest))
                }
                SetPill(weight: set.weightLabel,
                        reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                        load: nil, feel: set.feel, starred: set.edited ?? [],
                        pr: store.record(for: set) != nil)
                    .contentShape(Rectangle())
                    .onTapGesture { edit?(set) }
            }
        }

    }
}

struct ExerciseRow: View {
    let line: DayLine
    var edit: ((LiftSet) -> Void)?

    /// THE ICON SPANS BOTH LINES, THE NAME FLUSH RIGHT (his ask, 2026-10-11):
    /// the drawing, large, on the left, as tall as the name and the set row
    /// together; beside it the name right-aligned over the row, so the name
    /// and the newest set share the right edge. The row is narrower for it and
    /// scrolls.
    var body: some View {
        // THE SAME GAP EITHER SIDE OF THE ICON (his ask, 2026-10-11): `S.gap`
        // here, and `S.gap` is the row's own side padding where it is used.
        HStack(alignment: .center, spacing: S.gap) {
            ExerciseIcon(line.machine, size: 44)
                .frame(width: 46, height: 46)
            VStack(alignment: .trailing, spacing: 4) {
                Text(line.machine)
                    .font(S.font(size: S.small, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                ExercisePills(line: line, edit: edit)
            }
        }
    }
}
