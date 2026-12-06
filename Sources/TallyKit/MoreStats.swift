import Foundation

/// A HUNDRED AND TWENTY MORE NUMBERS, to pick from (2026-10-07).
///
/// His ask: "add more stats? do like +100 new stats we'll pick the ones to stay
/// later". So this is a tasting menu, numbered so he can say which survive,
/// and everything here is expected to be deleted or promoted. It lives in the
/// debug block for the reason `Totals` does: no stats commitment.
///
/// Same rules as `Totals`: live sessions only, tonnage from POUNDS sets only,
/// rests inside 10s-10min (the window `Store.restTarget` trusts).
public enum MoreStats {
    public typealias Row = (String, String)

    public static func sections(sessions: [Session], sets: [LiftSet], now: Date = Date(),
                                calendar: Calendar = .current) -> [(String, [Row])] {
        let live = sessions.filter { $0.deletedAt == nil }.sorted { $0.startTs < $1.startTs }
        guard !live.isEmpty else { return [] }
        let byID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let all = sets.filter { byID[$0.sessionId] != nil }.sorted { ($0.at, $0.seq) < ($1.at, $1.seq) }
        let finished = live.filter { $0.endTs != nil }
        let lb = all.filter { $0.unit == .lb }
        let bySession = Dictionary(grouping: all, by: \.sessionId)
        let byMachine = Dictionary(grouping: all, by: \.exercise.machine)

        // ---- helpers -------------------------------------------------------
        func n(_ v: Double) -> String { Int(v.rounded()).formatted(.number.grouping(.automatic)) }
        func d1(_ v: Double) -> String { String(format: "%.1f", v) }
        func pct(_ part: Int, _ whole: Int) -> String {
            whole == 0 ? "-" : "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
        }
        func median(_ xs: [Double]) -> Double? {
            guard !xs.isEmpty else { return nil }
            let s = xs.sorted()
            return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        }
        func clock(_ seconds: Double) -> String {
            let s = Int(seconds.rounded())
            return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                : String(format: "%d:%02d", s / 60, s % 60)
        }
        func hhmm(_ hours: Double) -> String {
            let h = Int(hours.truncatingRemainder(dividingBy: 24))
            return String(format: "%02d:%02d", h, Int((hours - floor(hours)) * 60))
        }
        func top<K>(_ counts: [K: Int]) -> (K, Int)? where K: Comparable {
            counts.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { ($0.key, $0.value) }
        }
        func tonnage(_ xs: [LiftSet]) -> Double {
            xs.filter { $0.unit == .lb }.reduce(0) { $0 + $1.weight * Double($1.reps) }
        }
        let date = DateFormatter()
        date.dateFormat = "MMM d"
        func day(_ d: Date) -> String { date.string(from: d).lowercased() }
        let weekdays = calendar.shortWeekdaySymbols.map { $0.lowercased() }

        func minutes(_ s: Session) -> Double? {
            if let m = s.summary?.minutes { return Double(m) }
            return s.endTs.map { $0.timeIntervalSince(s.startTs) / 60 }
        }
        /// Start time as hours, with the small hours counted as late night
        /// (01:00 is 25), because he trains near midnight.
        func startHour(_ s: Session) -> Double {
            let c = calendar.dateComponents([.hour, .minute], from: s.startTs)
            let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
            return h < 6 ? h + 24 : h
        }
        let rests = all.compactMap(\.restS).filter { (10...600).contains($0) }.map(Double.init)
        let durations = all.compactMap(\.durationS).filter { $0 >= 3 && $0 <= 300 }.map(Double.init)
        let gapsDays = zip(live, live.dropFirst()).map { $1.startTs.timeIntervalSince($0.startTs) / 86_400 }
        let dates = Array(Set(live.map { calendar.startOfDay(for: $0.startTs) })).sorted()
        let span = max(1, (calendar.dateComponents([.day], from: dates.first!, to: calendar.startOfDay(for: now)).day ?? 0) + 1)
        let mins = live.compactMap(minutes)
        let gymSeconds = mins.reduce(0, +) * 60

        var sections: [(String, [Row])] = []

        // ---- 1. calendar ---------------------------------------------------
        do {
            var rows: [Row] = []
            let last = live.last!
            rows.append(("days since last session",
                         "\(calendar.dateComponents([.day], from: calendar.startOfDay(for: last.startTs), to: calendar.startOfDay(for: now)).day ?? 0)"))
            rows.append(("longest gap", gapsDays.max().map { "\(d1($0)) days" } ?? "-"))
            rows.append(("shortest gap", gapsDays.min().map { "\(d1($0 * 24)) h" } ?? "-"))
            rows.append(("median gap", median(gapsDays).map { "\(d1($0)) days" } ?? "-"))
            let weekKey: (Date) -> String = {
                let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: $0)
                return "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
            }
            let perWeek = Dictionary(live.map { (weekKey($0.startTs), 1) }, uniquingKeysWith: +)
            rows.append(("weeks with a session", "\(perWeek.count) of \(max(1, span / 7 + 1))"))
            rows.append(("most sessions in a week", "\(perWeek.values.max() ?? 0)"))
            rows.append(("this week", "\(perWeek[weekKey(now)] ?? 0) sessions"))
            let month = calendar.dateComponents([.year, .month], from: now)
            let lastMonthDate = calendar.date(byAdding: .month, value: -1, to: now)!
            let lastMonth = calendar.dateComponents([.year, .month], from: lastMonthDate)
            let inMonth: (DateComponents) -> Int = { m in
                live.filter { calendar.dateComponents([.year, .month], from: $0.startTs) == m }.count
            }
            rows.append(("this month", "\(inMonth(month)) sessions"))
            rows.append(("last month", "\(inMonth(lastMonth)) sessions"))
            let byWeekday = Dictionary(live.map { (calendar.component(.weekday, from: $0.startTs), 1) },
                                       uniquingKeysWith: +)
            if let busiest = top(byWeekday) {
                rows.append(("busiest weekday", "\(weekdays[busiest.0 - 1]), \(busiest.1)"))
            }
            let quiet = (1...7).min { (byWeekday[$0] ?? 0, $0) < (byWeekday[$1] ?? 0, $1) } ?? 1
            rows.append(("quietest weekday", "\(weekdays[quiet - 1]), \(byWeekday[quiet] ?? 0)"))
            rows.append(("by weekday", (1...7).map { "\(weekdays[$0 - 1].prefix(2))\(byWeekday[$0] ?? 0)" }
                .joined(separator: " ")))
            rows.append(("sessions past midnight", "\(finished.filter { !calendar.isDate($0.startTs, inSameDayAs: $0.endTs!) }.count)"))
            let perDate = Dictionary(live.map { (calendar.startOfDay(for: $0.startTs), 1) }, uniquingKeysWith: +)
            rows.append(("days with two sessions", "\(perDate.values.filter { $0 > 1 }.count)"))
            let hours = live.map(startHour)
            rows.append(("average start", hhmm(hours.reduce(0, +) / Double(hours.count))))
            rows.append(("earliest start", hhmm(hours.min()!)))
            rows.append(("latest start", hhmm(hours.max()!)))
            rows.append(("starts after 21:00", pct(hours.filter { $0 >= 21 }.count, hours.count)))
            rows.append(("weekend share", pct(live.filter { calendar.isDateInWeekend($0.startTs) }.count, live.count)))
            var best = 1, run = 1
            for (a, b) in zip(dates, dates.dropFirst()) {
                run = calendar.dateComponents([.day], from: a, to: b).day == 1 ? run + 1 : 1
                best = max(best, run)
            }
            rows.append(("most days in a row", "\(best)"))
            sections.append(("calendar", rows))
        }

        // ---- 2. sessions ---------------------------------------------------
        do {
            var rows: [Row] = []
            let finishedMins = finished.compactMap(minutes)
            rows.append(("longest session", finishedMins.max().map { "\(n($0)) min" } ?? "-"))
            rows.append(("shortest session", finishedMins.min().map { "\(n($0)) min" } ?? "-"))
            rows.append(("median session", median(finishedMins).map { "\(n($0)) min" } ?? "-"))
            let setCounts = live.map { Double(bySession[$0.id]?.count ?? 0) }
            rows.append(("avg sets per session", d1(setCounts.reduce(0, +) / Double(live.count))))
            rows.append(("most sets in a session", n(setCounts.max() ?? 0)))
            rows.append(("fewest sets in a session", n(setCounts.min() ?? 0)))
            let exCounts = live.map { Double(Set((bySession[$0.id] ?? []).map(\.exercise.machine)).count) }
            rows.append(("avg exercises per session", d1(exCounts.reduce(0, +) / Double(live.count))))
            rows.append(("most exercises in a session", n(exCounts.max() ?? 0)))
            let repCounts = live.map { Double((bySession[$0.id] ?? []).reduce(0) { $0 + $1.reps }) }
            rows.append(("avg reps per session", n(repCounts.reduce(0, +) / Double(live.count))))
            rows.append(("most reps in a session", n(repCounts.max() ?? 0)))
            if let heavy = live.max(by: { tonnage(bySession[$0.id] ?? []) < tonnage(bySession[$1.id] ?? []) }) {
                rows.append(("biggest session", "\(n(tonnage(bySession[heavy.id] ?? []))) lb, \(heavy.split.rawValue) \(day(heavy.startTs))"))
            }
            if !all.isEmpty, gymSeconds > 0 {
                rows.append(("time per set", clock(gymSeconds / Double(all.count))))
            }
            let skips = live.flatMap { $0.skips ?? [] }
            rows.append(("sessions with a skip", "\(live.filter { !($0.skips ?? []).filter { $0.replacedBy == nil }.isEmpty }.count)"))
            rows.append(("skips", "\(skips.filter { $0.replacedBy == nil }.count)"))
            rows.append(("machines taken", "\(skips.filter { $0.replacedBy != nil }.count)"))
            let skipped = Dictionary(skips.filter { $0.replacedBy == nil }.map { ($0.machine, 1) }, uniquingKeysWith: +)
            rows.append(("most skipped", top(skipped).map { "\($0.0), \($0.1)" } ?? "-"))
            let taken = Dictionary(skips.filter { $0.replacedBy != nil }.map { ($0.machine, 1) }, uniquingKeysWith: +)
            rows.append(("most often taken", top(taken).map { "\($0.0), \($0.1)" } ?? "-"))
            let tags = live.flatMap { $0.tags ?? [] }
            rows.append(("sessions tagged", "\(live.filter { !($0.tags ?? []).isEmpty }.count)"))
            rows.append(("most used tag", top(Dictionary(tags.map { ($0, 1) }, uniquingKeysWith: +)).map { "#\($0.0), \($0.1)" } ?? "-"))
            rows.append(("unfinished sessions", "\(live.count - finished.count)"))
            let leads = Dictionary(live.compactMap { (bySession[$0.id] ?? []).first?.exercise.machine }.map { ($0, 1) },
                                   uniquingKeysWith: +)
            rows.append(("most common first", top(leads).map { "\($0.0), \($0.1)" } ?? "-"))
            let lasts = Dictionary(live.compactMap { (bySession[$0.id] ?? []).last?.exercise.machine }.map { ($0, 1) },
                                   uniquingKeysWith: +)
            rows.append(("most common last", top(lasts).map { "\($0.0), \($0.1)" } ?? "-"))
            sections.append(("sessions", rows))
        }

        // ---- 3. sets and reps ----------------------------------------------
        do {
            var rows: [Row] = []
            let reps = all.map { Double($0.reps) }
            rows.append(("avg reps per set", d1(reps.reduce(0, +) / Double(max(1, reps.count)))))
            rows.append(("median reps", median(reps).map(d1) ?? "-"))
            if let most = all.max(by: { $0.reps < $1.reps }) {
                rows.append(("most reps in a set", "\(most.reps), \(most.exercise.machine)"))
            }
            rows.append(("single-rep sets", "\(all.filter { $0.reps == 1 }.count)"))
            rows.append(("sets of 1-5 reps", pct(all.filter { (1...5).contains($0.reps) }.count, all.count)))
            rows.append(("sets of 6-12 reps", pct(all.filter { (6...12).contains($0.reps) }.count, all.count)))
            rows.append(("sets of 13+ reps", pct(all.filter { $0.reps >= 13 }.count, all.count)))
            rows.append(("partial reps", "\(all.reduce(0) { $0 + $1.partials })"))
            rows.append(("sets with partials", "\(all.filter { $0.partials > 0 }.count)"))
            rows.append(("sets typed by hand", "\(all.filter { ($0.edited ?? []).contains("added") }.count)"))
            rows.append(("sets corrected", "\(all.filter { !($0.edited ?? []).filter { $0 != "added" }.isEmpty }.count)"))
            let bw = all.filter { $0.unit == .bodyweight }
            rows.append(("bodyweight sets", "\(bw.count)"))
            rows.append(("bodyweight reps", n(Double(bw.reduce(0) { $0 + $1.reps }))))
            rows.append(("plates-a-side sets", "\(all.filter { $0.unit == .platesPerSide }.count)"))
            rows.append(("avg weight, pound sets", lb.isEmpty ? "-" : "\(n(lb.reduce(0) { $0 + $1.weight } / Double(lb.count))) lb"))
            rows.append(("distinct weights used", "\(Set(all.map { "\($0.exercise.machine)@\($0.weight)" }).count)"))
            rows.append(("distinct exercises", "\(byMachine.count)"))
            let sessionsPer = byMachine.mapValues { Set($0.map(\.sessionId)).count }
            rows.append(("exercises done once", "\(sessionsPer.values.filter { $0 == 1 }.count)"))
            rows.append(("exercises in 10+ sessions", "\(sessionsPer.values.filter { $0 >= 10 }.count)"))
            let perExerciseDay = Dictionary(grouping: all) { "\($0.sessionId)#\($0.exercise.machine)" }
            rows.append(("avg sets per exercise", d1(Double(all.count) / Double(max(1, perExerciseDay.count)))))
            sections.append(("sets and reps", rows))
        }

        // ---- 4. feel -------------------------------------------------------
        do {
            var rows: [Row] = []
            let felt = all.compactMap(\.feel)
            rows.append(("sets with a feel", pct(felt.count, all.count)))
            for feel in Feel.allCases {
                rows.append((feel.rawValue, pct(felt.filter { $0 == feel }.count, felt.count)))
            }
            rows.append(("most common feel", top(Dictionary(felt.map { ($0.rawValue, 1) }, uniquingKeysWith: +)).map(\.0) ?? "-"))
            rows.append(("heavy or failure sets", "\(felt.filter { $0 == .heavy || $0 == .failure }.count)"))
            let failures = Dictionary(all.filter { $0.feel == .failure }.map { ($0.exercise.machine, 1) }, uniquingKeysWith: +)
            rows.append(("most failures", top(failures).map { "\($0.0), \($0.1)" } ?? "-"))
            let heavyReps = all.filter { $0.feel == .heavy }.map { Double($0.reps) }
            rows.append(("avg reps when heavy", heavyReps.isEmpty ? "-" : d1(heavyReps.reduce(0, +) / Double(heavyReps.count))))
            let easyReps = all.filter { $0.feel == .easy }.map { Double($0.reps) }
            rows.append(("avg reps when easy", easyReps.isEmpty ? "-" : d1(easyReps.reduce(0, +) / Double(easyReps.count))))
            sections.append(("feel", rows))
        }

        // ---- 5. rest and tempo ---------------------------------------------
        do {
            var rows: [Row] = []
            rows.append(("median rest", median(rests).map(clock) ?? "-"))
            rows.append(("average rest", rests.isEmpty ? "-" : clock(rests.reduce(0, +) / Double(rests.count))))
            rows.append(("longest rest", rests.max().map(clock) ?? "-"))
            rows.append(("shortest rest", rests.min().map(clock) ?? "-"))
            rows.append(("rests over 5 min", "\(rests.filter { $0 > 300 }.count)"))
            rows.append(("rests under 1 min", "\(rests.filter { $0 < 60 }.count)"))
            let restTotal = rests.reduce(0, +)
            rows.append(("total rest", "\(d1(restTotal / 3600)) h"))
            rows.append(("median set length", median(durations).map(clock) ?? "-"))
            rows.append(("longest set", durations.max().map(clock) ?? "-"))
            let paced = all.compactMap { set -> (String, Double)? in
                guard let d = set.durationS, d >= 3, d <= 300, set.reps > 0 else { return nil }
                return (set.exercise.machine, Double(d) / Double(set.reps))
            }
            rows.append(("avg seconds per rep", paced.isEmpty ? "-" : d1(paced.map(\.1).reduce(0, +) / Double(paced.count))))
            let pace = Dictionary(grouping: paced, by: \.0).compactMapValues { xs -> Double? in
                xs.count >= 3 ? xs.map(\.1).reduce(0, +) / Double(xs.count) : nil
            }
            rows.append(("fastest reps", pace.min { $0.value < $1.value }.map { "\($0.key), \(d1($0.value))s" } ?? "-"))
            rows.append(("slowest reps", pace.max { $0.value < $1.value }.map { "\($0.key), \(d1($0.value))s" } ?? "-"))
            let underLoad = durations.reduce(0, +)
            rows.append(("under load, share of gym time", gymSeconds > 0 ? pct(Int(underLoad), Int(gymSeconds)) : "-"))
            rows.append(("resting, share of gym time", gymSeconds > 0 ? pct(Int(restTotal), Int(gymSeconds)) : "-"))
            let restBy: (Split) -> String = { split in
                let r = all.filter { byID[$0.sessionId]?.split == split }.compactMap(\.restS)
                    .filter { (10...600).contains($0) }.map(Double.init)
                return median(r).map(clock) ?? "-"
            }
            rows.append(("median rest push / pull / legs", "\(restBy(.push)) / \(restBy(.pull)) / \(restBy(.legs))"))
            sections.append(("rest and tempo", rows))
        }

        // ---- 6. load -------------------------------------------------------
        do {
            var rows: [Row] = []
            let total = tonnage(all)
            if let heaviest = lb.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }) {
                rows.append(("heaviest weight", "\(weightText(heaviest.weight)) lb, \(heaviest.exercise.machine)"))
            }
            let heaviestBy: (Split) -> String = { split in
                lb.filter { byID[$0.sessionId]?.split == split }.map(\.weight).max().map(weightText) ?? "-"
            }
            rows.append(("heaviest push / pull / legs", "\(heaviestBy(.push)) / \(heaviestBy(.pull)) / \(heaviestBy(.legs))"))
            if let biggest = lb.max(by: { $0.weight * Double($0.reps) < $1.weight * Double($1.reps) }) {
                rows.append(("biggest set", "\(n(biggest.weight * Double(biggest.reps))) lb, \(biggest.exercise.machine) \(weightText(biggest.weight))x\(biggest.reps)"))
            }
            let since: (Double) -> [LiftSet] = { days in all.filter { $0.at > now.addingTimeInterval(-days * 86_400) } }
            rows.append(("tonnage, last 7 days", "\(n(tonnage(since(7)))) lb"))
            rows.append(("tonnage, last 30 days", "\(n(tonnage(since(30)))) lb"))
            rows.append(("tonnage per week", "\(n(total / max(1, Double(span) / 7))) lb"))
            let tonBy: (Split) -> String = { split in n(tonnage(all.filter { byID[$0.sessionId]?.split == split })) }
            rows.append(("tonnage push / pull / legs", "\(tonBy(.push)) / \(tonBy(.pull)) / \(tonBy(.legs))"))
            rows.append(("tonnage per minute", gymSeconds > 0 ? "\(n(total / (gymSeconds / 60))) lb" : "-"))
            let tonByMachine = byMachine.mapValues(tonnage)
            rows.append(("most tonnage", tonByMachine.max { $0.value < $1.value }.map { "\($0.key), \(n($0.value)) lb" } ?? "-"))
            if let best = lb.max(by: { $0.weight * (1 + Double($0.reps) / 30) < $1.weight * (1 + Double($1.reps) / 30) }) {
                rows.append(("best estimated max", "\(n(best.weight * (1 + Double(best.reps) / 30))) lb, \(best.exercise.machine)"))
            }
            // First day's top weight against the latest day's, per exercise.
            var change: [String: Double] = [:]
            for (machine, group) in byMachine {
                let pounds = group.filter { $0.unit == .lb }
                let daysOf = Dictionary(grouping: pounds, by: \.sessionId)
                    .compactMap { id, xs -> (Date, Double)? in byID[id].map { ($0.startTs, xs.map(\.weight).max() ?? 0) } }
                    .sorted { $0.0 < $1.0 }
                if daysOf.count >= 2 { change[machine] = daysOf.last!.1 - daysOf.first!.1 }
            }
            rows.append(("most progress", change.max { $0.value < $1.value }.map { "\($0.key), +\(weightText($0.value)) lb" } ?? "-"))
            rows.append(("exercises gone up", "\(change.values.filter { $0 > 0 }.count)"))
            rows.append(("exercises gone down", "\(change.values.filter { $0 < 0 }.count)"))
            // PRs by replaying history in order, by the PR flash's own rule.
            var seen: [Exercise: [LiftSet]] = [:]
            var prs: [LiftSet] = []
            for set in all {
                let earlier = seen[set.exercise] ?? []
                if Progress.record(set, against: earlier) != nil { prs.append(set) }
                seen[set.exercise, default: []].append(set)
            }
            rows.append(("PRs", "\(prs.count)"))
            rows.append(("PRs, last 30 days", "\(prs.filter { $0.at > now.addingTimeInterval(-30 * 86_400) }.count)"))
            rows.append(("last PR", prs.last.map { "\($0.exercise.machine) \($0.label), \(day($0.at))" } ?? "-"))
            sections.append(("load", rows))
        }

        // ---- 7. gyms and body ----------------------------------------------
        do {
            var rows: [Row] = []
            let gyms = Dictionary(live.map { ($0.gym, 1) }, uniquingKeysWith: +)
            rows.append(("gyms used", "\(gyms.count)"))
            if let usual = top(gyms) {
                rows.append(("usual gym share", "\(pct(usual.1, live.count)), \(usual.0)"))
                rows.append(("sessions elsewhere", "\(live.count - usual.1)"))
            }
            let weighed = live.compactMap { s in s.bodyweight.map { (s.startTs, $0) } }
            rows.append(("sessions with bodyweight", "\(weighed.count)"))
            if let first = weighed.first, let last = weighed.last {
                let delta = last.1 - first.1
                rows.append(("bodyweight change", "\(delta >= 0 ? "+" : "")\(d1(delta)) lb"))
                if let heaviest = lb.map(\.weight).max() {
                    rows.append(("heaviest / bodyweight", "\(String(format: "%.2f", heaviest / last.1))x"))
                }
                rows.append(("tonnage per lb of you", n(tonnage(all) / last.1)))
            }
            let bwLoad = all.filter { $0.unit == .bodyweight }.compactMap { set in
                byID[set.sessionId]?.bodyweight.map { $0 * Double(set.reps) }
            }.reduce(0, +)
            rows.append(("bodyweight tonnage", bwLoad > 0 ? "\(n(bwLoad)) lb" : "needs a weigh-in"))
            sections.append(("gyms and body", rows))
        }

        // ---- 8. for fun ----------------------------------------------------
        do {
            var rows: [Row] = []
            let total = tonnage(all)
            rows.append(("in 45lb plates", n(total / 45)))
            rows.append(("in cars (3,000 lb)", d1(total / 3000)))
            rows.append(("in elephants (13,000 lb)", d1(total / 13_000)))
            rows.append(("reps per day since first", d1(Double(all.reduce(0) { $0 + $1.reps }) / Double(span))))
            rows.append(("sets per day since first", d1(Double(all.count) / Double(span))))
            rows.append(("share of days trained", pct(dates.count, span)))
            sections.append(("for fun", rows))
        }

        return sections
    }
}
