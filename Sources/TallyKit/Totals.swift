import Foundation

/// EVERYTHING-EVER NUMBERS, for the debug block of the info sheet (2026-10-07).
///
/// His ask: "total tonnage total days avg days, make it like stats screen, but
/// we dont want stats commitment so we keep it in debug". So it is a list of
/// labelled rows and nothing more: no chart, no screen of its own, no promise.
/// TONNAGE IS AN ANTI-FEATURE in SPEC as a metric to chase; here it is a fact
/// at the bottom of a debug list, which is the only place it is allowed.
///
/// Live sessions only, finished or not. Tonnage counts POUNDS sets only:
/// bodyweight has no load and plates per side is a count, not a weight.
public enum Totals {
    public static func rows(sessions: [Session], sets: [LiftSet], now: Date = Date(),
                            calendar: Calendar = .current) -> [(String, String)] {
        let live = sessions.filter { $0.deletedAt == nil }.sorted { $0.startTs < $1.startTs }
        let ids = Set(live.map(\.id))
        let mine = sets.filter { ids.contains($0.sessionId) }
        guard let first = live.first else { return [("history", "none yet")] }

        func grouped(_ n: Double) -> String {
            Int(n.rounded()).formatted(.number.grouping(.automatic))
        }
        func oneDecimal(_ n: Double) -> String { String(format: "%.1f", n) }
        let day = DateFormatter()
        day.dateFormat = "MMM d yyyy"

        let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: first.startTs),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let dates = Set(live.map { calendar.startOfDay(for: $0.startTs) })
        let gaps = zip(live, live.dropFirst()).map { $1.startTs.timeIntervalSince($0.startTs) / 86_400 }
        let weeks = max(1, Double(span) / 7)

        let pounds = mine.filter { $0.unit == .lb }
        let tonnage = pounds.reduce(0) { $0 + $1.weight * Double($1.reps) }
        let reps = mine.reduce(0) { $0 + $1.reps }
        let minutes = live.compactMap { session -> Double? in
            if let m = session.summary?.minutes { return Double(m) }
            return session.endTs.map { $0.timeIntervalSince(session.startTs) / 60 }
        }
        let underLoad = mine.compactMap(\.durationS).reduce(0, +)
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let lastWeek = live.filter { $0.startTs > weekAgo }
        let lastWeekIDs = Set(lastWeek.map(\.id))

        var bySplit: [Split: Int] = [:]
        for session in live { bySplit[session.split, default: 0] += 1 }
        let setsBy = Dictionary(grouping: mine, by: \.exercise.machine).mapValues(\.count)
        let favourite = setsBy.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }
        let heaviest = pounds.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }

        var rows: [(String, String)] = [
            ("first day", day.string(from: first.startTs).lowercased()),
            ("since then", "\(span) days"),
            ("days trained", "\(dates.count)"),
            ("sessions", "\(live.count)"),
            ("push / pull / legs", "\(bySplit[.push] ?? 0) / \(bySplit[.pull] ?? 0) / \(bySplit[.legs] ?? 0)"),
            ("per week", oneDecimal(Double(live.count) / weeks)),
        ]
        if !gaps.isEmpty {
            rows.append(("avg days between", oneDecimal(gaps.reduce(0, +) / Double(gaps.count))))
        }
        rows += [
            ("sets", grouped(Double(mine.count))),
            ("reps", grouped(Double(reps))),
            ("tonnage", "\(grouped(tonnage)) lb"),
            ("tonnage per session", "\(grouped(tonnage / Double(live.count))) lb"),
        ]
        if !minutes.isEmpty {
            let total = minutes.reduce(0, +)
            rows.append(("time in the gym", "\(oneDecimal(total / 60)) h"))
            rows.append(("avg session", "\(grouped(total / Double(minutes.count))) min"))
        }
        if underLoad > 0 {
            rows.append(("time under load", "\(oneDecimal(Double(underLoad) / 3600)) h"))
        }
        rows.append(("last 7 days", "\(lastWeek.count) sessions, "
                     + "\(mine.filter { lastWeekIDs.contains($0.sessionId) }.count) sets"))
        if let favourite {
            rows.append(("most sets", "\(favourite.key), \(favourite.value)"))
        }
        if let heaviest {
            rows.append(("heaviest", "\(heaviest.exercise.machine) \(weightText(heaviest.weight))x\(heaviest.reps)"))
        }
        return rows
    }
}

extension Totals {
    /// One exercise he has done, for the info sheet's list.
    public struct Done: Identifiable, Sendable {
        public var id: String { machine }
        public let machine: String
        /// Which gym its card opens at: the current one if he has done it
        /// there, else wherever he did it last. Identity is `(machine, gym)`.
        public let gym: String
        /// The split it is done on most.
        public let split: Split
        public let sets: Int
    }

    /// Every exercise with a live set, most sets first.
    public static func exercises(sessions: [Session], sets: [LiftSet], gym: String) -> [Done] {
        let live = Dictionary(sessions.filter { $0.deletedAt == nil }.map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        let mine = sets.filter { live[$0.sessionId] != nil }
        return Dictionary(grouping: mine, by: \.exercise.machine).map { machine, group in
            let splits = Dictionary(group.compactMap { live[$0.sessionId]?.split }.map { ($0, 1) },
                                    uniquingKeysWith: +)
            let latest = group.max { $0.at < $1.at }
            return Done(machine: machine,
                        gym: group.contains { $0.exercise.gym == gym } ? gym : latest?.exercise.gym ?? gym,
                        split: splits.max { $0.value < $1.value }?.key ?? .push,
                        sets: group.count)
        }
        .sorted { ($0.sets, $1.machine) > ($1.sets, $0.machine) }
    }
}
