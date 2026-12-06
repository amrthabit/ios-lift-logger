import Foundation

/// RE-DECIDING THE DAY: the machine is taken, the order is stale, or there is
/// less time than there was. Three ways a planned day meets a real gym, all
/// reading `Anatomy` and all ending in an order he can still drag by hand.
extension Store {

    // MARK: - Machine taken (GitHub #2)

    /// What "machine taken" will do, already worked out, with the words for
    /// its button.
    ///
    /// ONLY FROM READY, AND ONLY ON AN UNTOUCHED EXERCISE, for the reason
    /// `editPlan` gives: a set in flight belongs to the exercise it started on,
    /// and an exercise with sets on it is a place he is standing, not a plan.
    public struct TakenSwap: Sendable {
        public enum Kind: Sendable { case swap, substitute, later }
        /// The one he walked up to and found taken.
        public let current: Exercise
        /// What he does instead, now.
        public let next: Exercise
        public let kind: Kind
        /// The rest of the day after the change.
        public let plan: [Exercise]

        public var label: String {
            switch kind {
            case .swap: return "taken: swap with \(next.machine)"
            case .substitute: return "taken: do \(next.machine) instead"
            case .later: return "taken: \(next.machine) first"
            }
        }

        /// THE TILE'S WORDS, short (his ask, 2026-10-11, after "taken: do incline
        /// dumbbell instead" ran off the tile): `taken` is said once, above, so
        /// what is left is just what he does instead.
        public var short: String {
            switch kind {
            case .swap: return "\(next.machine) now"
            case .substitute: return "do \(next.machine)"
            case .later: return "\(next.machine) first"
            }
        }

        public static let caption = "switch"

        public var symbol: String {
            switch kind {
            case .swap: return "arrow.up.arrow.down"
            case .substitute: return "arrow.triangle.swap"
            case .later: return "forward"
            }
        }
    }

    /// How long a machine he called taken stays taken: five minutes, his
    /// number. About one set somewhere else.
    nonisolated static let takenFor: TimeInterval = 5 * 60

    /// ONE BUTTON, AND IT TRIES THE SMALLEST CHANGE FIRST.
    ///
    /// His rule (2026-10-06): "it should first just swap current and next
    /// exercise and if not possible due to a scheduling conflict rule then do
    /// substitution". So, in order:
    ///
    /// 1. **Swap** with the next exercise: it comes forward, the taken one goes
    ///    straight after it. The day keeps every exercise and moves by one.
    /// 2. **Substitute** its best stand-in, when the swap breaks a rule. The
    ///    taken one leaves the day rather than following later - doing leg
    ///    press AND squat because squat was busy is two quad lifts, not a
    ///    swap. It is still on the strip, one tap away.
    /// 3. **Defer**: bring forward the first later exercise that breaks no
    ///    rule, and put the taken one at the earliest slot that breaks none.
    ///
    /// THE RULES, the same three everywhere:
    /// - Nothing he called taken in the last five minutes comes next.
    /// - Nothing that repeats the muscle he has just finished comes next
    ///   ("no leg press right after squat").
    /// - The taken one is not put straight next to its own muscle.
    public var takenOption: TakenSwap? {
        guard case .ready(let config, _) = state, let session = openSession else { return nil }
        let machine = config.exercise.machine
        let doneList = doneExercises.map(\.machine)
        let done = Set(doneList)
        guard !done.contains(machine) else { return nil }
        var rest = remainingExercises.map(\.machine)
        guard let at = rest.firstIndex(of: machine) else { return nil }
        rest.remove(at: at)

        let now = Date()
        let taken = Set(recentlyTaken.filter { now.timeIntervalSince($0.value) < Store.takenFor }.keys)
            .union([machine])
        let justWorked = doneList.last
        func canComeNext(_ m: String) -> Bool {
            !taken.contains(m) && !(justWorked.map { Anatomy.clash($0, m) } ?? false)
        }
        let gym = session.gym
        func make(_ first: String, _ kind: TakenSwap.Kind, _ order: [String]) -> TakenSwap {
            TakenSwap(current: config.exercise, next: Exercise(machine: first, gym: gym),
                      kind: kind, plan: order.map { Exercise(machine: $0, gym: gym) })
        }

        // 1. SWAP with the next one.
        if let next = rest.first, canComeNext(next), !Anatomy.clash(next, machine),
           !(rest.dropFirst().first.map { Anatomy.clash($0, machine) } ?? false) {
            var order = rest
            order.insert(machine, at: 1)
            return make(next, .swap, order)
        }

        // 2. SUBSTITUTE: a stand-in not already in the day by preference.
        let menu = Set(Store.menu(for: session.split, gym: session.gym, from: doc)
            .map(\.config.exercise.machine))
        let candidates = alternates(for: machine)
            .filter { menu.contains($0) && !done.contains($0) && canComeNext($0) }
        if let pick = candidates.first(where: { !rest.contains($0) }) ?? candidates.first {
            return make(pick, .substitute, [pick] + rest.filter { $0 != pick })
        }

        // 3. DEFER: the first that may come next, the taken one where it fits.
        if let next = rest.first(where: canComeNext) ?? rest.first(where: { !taken.contains($0) }) {
            var order = rest.filter { $0 != next }
            order.insert(next, at: 0)
            return make(next, .later, Arrange.reinsert(machine, into: order, from: 1))
        }
        return nil
    }

    /// Do it, and remember the machine was taken. `editPlan` moves the session
    /// to the new first exercise and keeps the rest clock running, which is
    /// exactly what walking to another machine is.
    public func applyTaken(_ swap: TakenSwap) {
        recentlyTaken[swap.current.machine] = Date()
        // A bare row with what replaced it (#20), written before the plan
        // changes so its slot is where the taken one sat.
        noteSkip(swap.current.machine, replacedBy: swap.next.machine)
        editPlan(swap.plan, noteSkips: false)
    }

    // MARK: - His own alternates

    /// WHAT STANDS IN FOR AN EXERCISE: his list if he has edited it, the
    /// curated table's otherwise. Edited in the exercise panel (2026-10-06).
    ///
    /// ON THE PHONE, NOT IN THE DOCUMENT. It is a preference about which
    /// machine he walks to, and the sync merge returns only the lists it
    /// knows - a new top-level key in the document would be dropped by the
    /// server on the next sync. UserDefaults keeps it simply and locally.
    public func alternates(for machine: String) -> [String] {
        Store.alternateOverrides()[machine] ?? Anatomy.alternates(machine)
    }

    public func setAlternates(_ list: [String], for machine: String) {
        var all = Store.alternateOverrides()
        all[machine] = list
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: Store.alternatesKey)
        }
        objectWillChange.send()
    }

    nonisolated static let alternatesKey = "alternateOverrides"

    nonisolated static func alternateOverrides() -> [String: [String]] {
        guard let data = UserDefaults.standard.data(forKey: alternatesKey) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }

    /// Every exercise on the same split as this one, the pool alternates are
    /// picked from.
    public func splitmates(of machine: String) -> [String] {
        for split in Split.allCases {
            let names = Store.menu(for: split, gym: lastGym, from: doc).map(\.config.exercise.machine)
            if names.contains(machine) { return names.filter { $0 != machine } }
        }
        return []
    }

    // MARK: - Time budget (GitHub #5)

    /// HOW LONG ONE EXERCISE TAKES HIM, in minutes, from his own log.
    ///
    /// The same rule as the rest target: measure him, never ask him. Sets per
    /// session, set duration and rest are each his median on this exercise,
    /// with a plain fallback for one he has barely done. The first set's rest
    /// is the walk over from the last machine, so it is counted like any other.
    public func minutes(for machine: String) -> Double {
        let live = Set(liveSessions.map(\.id))
        let sets = doc.sets.filter { $0.exercise.machine == machine && live.contains($0.sessionId) }
        let perSession = Dictionary(grouping: sets, by: \.sessionId).values.map { Double($0.count) }
        let count = Store.median(perSession) ?? 3
        let duration = Store.median(sets.compactMap { $0.durationS.map(Double.init) }
            .filter { $0 >= 5 }) ?? 40
        let rest = Double(restTarget(for: machine))
        return count * (duration + rest) / 60
    }

    /// The idle screen's day, start to finish, as the sum of its exercises.
    public var plannedMinutes: Double {
        guard case .idle(_, let plan) = state else { return 0 }
        return plan.filter(\.included).reduce(0) { $0 + minutes(for: $1.config.exercise.machine) }
    }

    /// FIT THE DAY TO `budget` MINUTES, SHORTER OR LONGER.
    ///
    /// Over budget: exercises are switched OFF, extras first, then
    /// accessories, latest first, never the leader. Under budget: switched-off
    /// exercises are switched ON, the ones he does MOST OFTEN on this split
    /// first, while each still fits (his words: "adding most common exercises
    /// first"). Either way it is the same list afterwards - one tap on any row
    /// undoes any of it.
    public func fitDay(to budget: Double) {
        guard case .idle(let split, var plan) = state else { return }
        let order = plan.filter(\.included).map(\.config.exercise.machine)
        let total = order.reduce(0) { $0 + minutes(for: $1) }

        if total > budget {
            let dropped = Set(Arrange.trim(order, minutes: budget) { self.minutes(for: $0) })
            for index in plan.indices where dropped.contains(plan[index].config.exercise.machine) {
                plan[index].included = false
            }
        } else {
            let live = Set(liveSessions.filter { $0.split == split }.map(\.id))
            var sessionsWith: [String: Set<String>] = [:]
            for set in doc.sets where live.contains(set.sessionId) {
                sessionsWith[set.exercise.machine, default: []].insert(set.sessionId)
            }
            // Most often first; never done at all goes last, in menu order.
            let offers = plan.indices.filter { !plan[$0].included }
                .sorted {
                    (sessionsWith[plan[$0].config.exercise.machine]?.count ?? 0)
                        > (sessionsWith[plan[$1].config.exercise.machine]?.count ?? 0)
                }
            var running = total
            var added: [Int] = []
            for index in offers {
                let cost = minutes(for: plan[index].config.exercise.machine)
                if running + cost <= budget {
                    running += cost
                    added.append(index)
                }
            }
            guard !added.isEmpty else { return }
            // In the order they were chosen, after what is already on.
            let addedRows = added.map { index -> PlanItem in
                var row = plan[index]
                row.included = true
                return row
            }
            let addedSet = Set(added)
            let kept = plan.indices.filter { !addedSet.contains($0) }.map { plan[$0] }
            plan = kept.filter(\.included) + addedRows + kept.filter { !$0.included }
        }
        state = .idle(split, plan: Store.settle(plan))
        // Not A or B any more: it is custom now (2026-10-07).
        keepAsCustom()
        save()
    }

    nonisolated static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
