import Foundation

/// WHAT EACH EXERCISE IS FOR, and what can stand in for it.
///
/// One table, curated by hand, because four features read it: the alternates
/// list (GitHub #1), "machine taken" (#2), the shuffled day (#3, since removed) and the time
/// budget (#5). Each needed a different slice of the same fact - what an
/// exercise works, and how much it matters - and four private guesses at it
/// would disagree with each other within a week.
///
/// BY HAND, NEVER INFERRED, for the reason the drawings are: "back extension"
/// and "leg extension" are one edit apart and mean different muscles. A wrong
/// alternate is worse than none - it sends him to a machine that does not do
/// the job - so where nothing honest exists the list is empty.
///
/// ONE PRIMARY MUSCLE, no helpers. Helpers existed only for weekly hard sets
/// per muscle, which he rejected (#10). Back-to-back is judged on the primary
/// alone, which is how he talks about it.
///
/// AN EXERCISE HE ADDED HIMSELF has no row. It counts as its own muscle, so it
/// never clashes with anything, and it has no alternates; both are honest
/// answers about something the table has never seen.
public enum Muscle: String, Codable, Sendable {
    case chest, shoulders, rearDelts, triceps, lats, upperBack, biceps, forearms
    case lowerBack, quads, hamstrings, glutes, calves, adductors, abductors, core, neck
}

/// How much an exercise matters to the day. The time budget drops the highest
/// tier first.
public enum Tier: Int, Codable, Sendable, Comparable {
    /// The lifts the day is built around.
    case main = 1
    /// Isolation that serves the main lifts.
    case accessory = 2
    /// Grip, neck, tests, odd jobs: first to go when time is short.
    case extra = 3

    public static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
}

public enum Anatomy {
    public struct Entry: Sendable {
        public let muscle: Muscle
        public let tier: Tier
        /// Best stand-in first. Only exercises on the SAME split, since that is
        /// the menu the session has to offer.
        public let alternates: [String]
    }

    static let table: [String: Entry] = {
        func e(_ m: Muscle, _ t: Tier, _ alts: [String] = []) -> Entry {
            Entry(muscle: m, tier: t, alternates: alts)
        }
        return [
            // PUSH
            "incline barbell": e(.chest, .main, ["incline dumbbell", "flat barbell bench", "flat dumbbell"]),
            "flat dumbbell": e(.chest, .main, ["flat barbell bench", "incline dumbbell", "machine fly"]),
            "flat barbell bench": e(.chest, .main, ["flat dumbbell", "incline barbell"]),
            "incline dumbbell": e(.chest, .main, ["incline barbell", "flat dumbbell"]),
            "machine fly": e(.chest, .accessory, ["flat dumbbell"]),
            // Dips load the chest at his depth more than the triceps; that is
            // where they sit in the day too, after the presses.
            "dips": e(.chest, .main, ["pushups", "flat dumbbell"]),
            "pushups": e(.chest, .extra, ["dips"]),
            "overhead dumbbell": e(.shoulders, .main, ["shoulder press machine", "overhead press machine"]),
            "shoulder press machine": e(.shoulders, .accessory, ["overhead press machine", "overhead dumbbell"]),
            "overhead press machine": e(.shoulders, .accessory, ["shoulder press machine", "overhead dumbbell"]),
            "lateral raise seated DB": e(.shoulders, .accessory, ["lateral raise machine"]),
            "lateral raise machine": e(.shoulders, .accessory, ["lateral raise seated DB"]),
            "overhead ext EZ": e(.triceps, .accessory, ["pushdown V bar"]),
            "pushdown V bar": e(.triceps, .accessory, ["overhead ext EZ"]),
            "captains chair knee raise": e(.core, .extra),
            "wrist curl": e(.forearms, .extra),
            "wrist extension": e(.forearms, .extra),
            "dead hang": e(.forearms, .extra),

            // PULL
            "wide grip pull ups": e(.lats, .main, ["lat pulldown", "semi-sup pull ups", "close grip pull ups"]),
            "semi-sup pull ups": e(.lats, .main, ["close grip pull ups", "lat pulldown", "wide grip pull ups"]),
            "close grip pull ups": e(.lats, .main, ["semi-sup pull ups", "lat pulldown"]),
            "lat pulldown": e(.lats, .accessory, ["wide grip pull ups"]),
            "barbell row": e(.upperBack, .main, ["single arm DB row"]),
            "single arm DB row": e(.upperBack, .accessory, ["barbell row"]),
            "rear delt flye": e(.rearDelts, .accessory, ["face pulls"]),
            "face pulls": e(.rearDelts, .accessory, ["rear delt flye"]),
            "back extension": e(.lowerBack, .accessory),
            "EZ curl": e(.biceps, .accessory, ["hammer curls", "reverse curl EZ"]),
            "hammer curls": e(.biceps, .accessory, ["EZ curl", "reverse curl EZ"]),
            "reverse curl EZ": e(.forearms, .extra, ["hammer curls"]),
            "shrugs": e(.upperBack, .extra, ["farmer hold"]),
            "farmer hold": e(.forearms, .extra, ["shrugs"]),
            "neck isometrics": e(.neck, .extra),

            // LEGS
            "squat": e(.quads, .main, ["leg press"]),
            "leg press": e(.quads, .main, ["squat"]),
            "leg extension": e(.quads, .accessory, ["leg press"]),
            "bodyweight squat": e(.quads, .extra, ["deficit single leg squat"]),
            "deficit single leg squat": e(.quads, .extra, ["bodyweight squat"]),
            "RDL": e(.hamstrings, .main, ["hip thrust", "seated leg curl", "lying leg curl"]),
            "seated leg curl": e(.hamstrings, .accessory, ["lying leg curl"]),
            "lying leg curl": e(.hamstrings, .accessory, ["seated leg curl"]),
            "hip thrust": e(.glutes, .accessory, ["RDL"]),
            "standing calf": e(.calves, .accessory, ["horizontal calf", "seated calf bent knee"]),
            "horizontal calf": e(.calves, .accessory, ["standing calf", "seated calf bent knee"]),
            "seated calf bent knee": e(.calves, .accessory, ["standing calf", "horizontal calf"]),
            "hip abduction": e(.abductors, .extra),
            "adductor machine": e(.adductors, .extra),
        ]
    }()

    public static func entry(_ machine: String) -> Entry? { table[machine] }

    /// The primary muscle, or nil for one he added himself.
    public static func muscle(_ machine: String) -> Muscle? { table[machine]?.muscle }

    /// An unknown exercise is treated as an accessory: neither protected like
    /// a main lift nor the first thing thrown out.
    public static func tier(_ machine: String) -> Tier { table[machine]?.tier ?? .accessory }

    public static func alternates(_ machine: String) -> [String] { table[machine]?.alternates ?? [] }

    /// True when two exercises would put the same muscle back to back. An
    /// exercise the table does not know never clashes.
    public static func clash(_ a: String, _ b: String) -> Bool {
        guard let x = muscle(a), let y = muscle(b) else { return false }
        return x == y
    }
}

/// PURE ORDERING, so each rule can be read on its own and none of it needs a
/// Store to exercise.
public enum Arrange {
    /// Where to put `machine` back into `order` so it does not sit next to the
    /// same muscle: the EARLIEST slot at or after `from` with no clash on either
    /// side. The end of the list if every slot clashes.
    public static func reinsert(_ machine: String, into order: [String], from: Int) -> [String] {
        var out = order
        let start = max(0, min(from, order.count))
        for slot in start...order.count {
            let before = slot > 0 ? order[slot - 1] : nil
            let after = slot < order.count ? order[slot] : nil
            if !(before.map { Anatomy.clash($0, machine) } ?? false),
               !(after.map { Anatomy.clash($0, machine) } ?? false) {
                out.insert(machine, at: slot)
                return out
            }
        }
        out.append(machine)
        return out
    }

    /// How many neighbouring pairs share a muscle.
    public static func clashes(_ order: [String]) -> Int {
        zip(order, order.dropFirst()).filter { Anatomy.clash($0, $1) }.count
    }

    /// WHAT TO DROP to fit a budget. Never the leader. The highest tier goes
    /// first, and within a tier the one furthest down the day, since the end of
    /// a day is what gets cut when time runs out anyway.
    ///
    /// Returns the machines to switch off, in the order they were dropped.
    public static func trim(_ order: [String], minutes: Double,
                            cost: (String) -> Double) -> [String] {
        guard order.count > 1 else { return [] }
        var kept = order
        var dropped: [String] = []
        var total = order.reduce(0) { $0 + cost($1) }
        while total > minutes, kept.count > 1 {
            let candidates = kept.indices.dropFirst()
            guard let victim = candidates.max(by: { a, b in
                (Anatomy.tier(kept[a]), a) < (Anatomy.tier(kept[b]), b)
            }) else { break }
            total -= cost(kept[victim])
            dropped.append(kept.remove(at: victim))
        }
        return dropped
    }
}
