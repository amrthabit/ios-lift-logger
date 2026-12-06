import SwiftUI
import TallyKit

/// RECENTS IS THIS CALENDAR AND NOTHING ELSE (his ask, 2026-10-11): one month,
/// big, each day's whole cell coloured for how that day went and labelled with
/// the split trained on it.
///
/// - a day with a session: FULL GREEN, with `push` / `pull` / `legs` under the
///   number
/// - the first day without one after a session: LIGHT GREEN - a rest day is
///   part of training, but it is not a session
/// - the second day in a row without one: GREY
/// - the third: RED
/// - the fourth and every one after: EXTRA RED
///
/// So a gap is read as a run: one day off is nothing, two is a pause, three is a
/// slip, four is a lapse. Days before the first session ever and days that have
/// not happened yet have no fill, and today without a session yet is a ring, not
/// a verdict - the day is not over.
///
/// MONTHS SCROLL VERTICALLY, oldest at the top and THIS ONE AT THE BOTTOM, where
/// the screen opens (his asks, 2026-10-11: "make recents scroll vertically, no
/// < > buttons", then "recents should show current at bottom"). It reads down
/// like time does. Each month is its title over its grid.
///
/// Tapping a day with a session opens its session screen.
struct CalendarCard: View {
    let sessions: [Session]
    /// The month at the top of the scroll, kept by RECENTS across opening a
    /// day and coming back (his ask, 2026-10-11): the calendar is rebuilt when
    /// the session screen closes, and without this it fell back to the bottom.
    @Binding var top: Date?
    let open: (Session) -> Void

    static let rowHeight: CGFloat = 64

    enum Mood { case trained, rest, grey, red, extra, pending }

    private static var cal: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2   // weeks start on Monday, as the exercise panel's do
        return c
    }

    /// Each day's mood, from the first session to today.
    private var moods: [Date: Mood] {
        let cal = Self.cal
        let byDay = Dictionary(grouping: sessions) { cal.startOfDay(for: $0.startTs) }
        guard let first = byDay.keys.min() else { return [:] }
        let today = cal.startOfDay(for: Date())
        var out: [Date: Mood] = [:]
        var gap = 0
        var day = first
        while day <= today {
            if byDay[day] != nil {
                gap = 0
                out[day] = .trained
            } else {
                gap += 1
                if day == today {
                    out[day] = .pending
                } else {
                    out[day] = gap == 1 ? .rest : gap == 2 ? .grey : gap == 3 ? .red : .extra
                }
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? today.addingTimeInterval(86_400)
        }
        return out
    }

    /// Every month from the first session's to this one, oldest first.
    private var months: [Date] {
        let cal = Self.cal
        let now = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        guard let first = sessions.map(\.startTs).min(),
              let start = cal.date(from: cal.dateComponents([.year, .month], from: first))
        else { return [now] }
        var out: [Date] = []
        var m = now
        while m >= start, out.count < 600 {
            out.append(m)
            m = cal.date(byAdding: .month, value: -1, to: m) ?? start.addingTimeInterval(-1)
        }
        return out.reversed()
    }

    var body: some View {
        let cal = Self.cal
        let moods = moods
        let byDay = Dictionary(grouping: sessions) { cal.startOfDay(for: $0.startTs) }
        VStack(spacing: 10) {
            legend
            ScrollView {
                LazyVStack(alignment: .leading, spacing: S.gap * 2) {
                    ForEach(months, id: \.self) { month in
                        monthView(month, moods: moods, byDay: byDay)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, S.gap)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(top == nil ? .bottom : .top)
            .scrollPosition(id: $top, anchor: .top)
            .clipShape(RoundedRectangle(cornerRadius: S.corner))
        }
        .frame(maxHeight: .infinity)
    }

    private func monthView(_ month: Date, moods: [Date: Mood],
                           byDay: [Date: [Session]]) -> some View {
        let cal = Self.cal
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let rows = (lead + days + 6) / 7
        return VStack(alignment: .leading, spacing: 8) {
            Text(Self.title(month))
                .font(S.font(size: S.body + 4, weight: .black))
            HStack(spacing: 4) {
                ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                    Text(["M", "T", "W", "T", "F", "S", "S"][i])
                        .font(S.font(size: S.small - 2, weight: .bold))
                        .foregroundStyle(S.dim)
                        .frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 4) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { c in
                            let n = r * 7 + c - lead + 1
                            if n >= 1 && n <= days {
                                let date = cal.date(byAdding: .day, value: n - 1, to: month) ?? month
                                let key = cal.startOfDay(for: date)
                                cell(n, mood: moods[key],
                                     today: cal.isDateInToday(date),
                                     sessions: (byDay[key] ?? []).sorted { $0.startTs < $1.startTs })
                            } else {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .frame(height: Self.rowHeight)
                }
            }
        }
    }

    /// THE WHOLE CELL IS THE DAY'S COLOUR, the number large on it and the split
    /// under the number. Ink on full green is `onLive`, as on `start`.
    private func cell(_ n: Int, mood: Mood?, today: Bool, sessions: [Session]) -> some View {
        DayCell(n: n, mood: mood, today: today, sessions: sessions, open: open)
    }

    static func colour(_ mood: Mood?) -> Color {
        switch mood {
        case .trained: return S.live
        case .rest: return S.live.opacity(0.32)
        case .grey: return S.dim.opacity(0.35)
        case .red: return S.scale[3]
        case .extra: return S.danger
        case .pending, .none: return .clear
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            key(S.live, "trained")
            key(S.live.opacity(0.32), "rest")
            key(S.dim.opacity(0.35), "2nd off")
            key(S.scale[3], "3rd")
            key(S.danger, "4th+")
        }
        .font(S.font(size: S.small - 2, weight: .bold))
        .foregroundStyle(S.dim)
    }

    private func key(_ colour: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(colour).frame(width: 7, height: 7)
            Text(text).lineLimit(1)
        }
    }

    private static func title(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: date).uppercased()
    }
}

/// ONE DAY OF THE CALENDAR. Its own view so it can hold a popover.
///
/// TWO SESSIONS ON ONE DAY SHOW BOTH (his ask, 2026-10-11): a line per
/// session, its split, rather than one line per distinct split - two push days
/// read `push` twice. Tapping a day with one session opens it; with more, the
/// app's popover (`Floating`) lists them by split and start time to pick from.
private struct DayCell: View {
    let n: Int
    let mood: CalendarCard.Mood?
    let today: Bool
    let sessions: [Session]
    let open: (Session) -> Void
    @State private var choosing = false

    var body: some View {
        let ink: Color = mood == .trained || mood == .extra ? S.onLive
            : mood == nil ? S.rule : S.fg
        VStack(spacing: 1) {
            Text("\(n)")
                .font(S.font(size: S.body + 4, weight: .black))
                .monospacedDigit()
            ForEach(sessions, id: \.id) { session in
                Text(session.split.rawValue)
                    .font(S.font(size: S.small - 4, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(CalendarCard.colour(mood)))
        .overlay {
            if today {
                RoundedRectangle(cornerRadius: S.corner)
                    .strokeBorder(mood == .pending ? S.dim : S.fg, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if sessions.count > 1 { choosing = true } else if let only = sessions.first { open(only) }
        }
        .floating($choosing) {
            VStack(spacing: 6) {
                ForEach(sessions, id: \.id) { session in
                    HStack {
                        Text(session.split.rawValue)
                            .font(S.font(size: S.body, weight: .black))
                        Spacer(minLength: 16)
                        Text(Self.time(session.startTs))
                            .font(S.font(size: S.small, weight: .bold))
                            .foregroundStyle(S.dim)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 14)
                    .frame(width: 200, height: 44)
                    .background(RoundedRectangle(cornerRadius: S.cornerPill).fill(S.fg.opacity(0.10)))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        choosing = false
                        open(session)
                    }
                }
            }
        }
    }

    private static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: date).lowercased()
    }
}

