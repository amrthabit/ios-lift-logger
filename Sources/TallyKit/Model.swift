import Foundation

/// The records. Three of them, matching SPEC.md.
///
/// Every record carries a stable `id` and a timestamp from birth, and nothing is
/// keyed by array position. That is the whole requirement phase 1 has to meet so
/// that phase 2's server is a sync rather than a migration.

/// How a weight is expressed. NEVER normalise between these.
///
/// Plates per side does not convert to pounds: the Hammer Strength sled weight
/// is unknown, so `3 plates/side` is a number that only compares to itself. The
/// health log already carries this rule and this field is how the app honours it.
public enum Unit: String, Codable, Sendable {
    case lb
    case bodyweight = "bw"
    case platesPerSide = "plates_per_side"
}

/// The five words. Exactly these, in this order.
///
/// They replaced an older four (barely/easy/clean/grinding) which could not
/// separate "left reps on the table" from "should not have loaded this".
/// `~/health/CLAUDE.md` uses the same set, so a log line copies straight across.
public enum Feel: String, Codable, CaseIterable, Sendable {
    case tooEasy = "too easy"
    case easy
    case medium
    case heavy
    case failure
}

public enum Split: String, Codable, CaseIterable, Sendable {
    case push, pull, legs
}

/// A machine at a gym. THE KEY INCLUDES THE GYM, and that is the point.
///
/// "seated calf" meant two different machines in the health log and produced a
/// wrong conclusion that stood for weeks. The two gyms also disagree on load:
/// the Second Gym leg curl reads much lighter than the Main Gym one,
/// and the Main Gym lat pulldown is a 4-station tower that reads heavier than
/// its plate number.
///
/// So an exercise is not a name. It is a machine AT a place, and numbers from
/// one never compare to numbers from the other.
public struct Exercise: Codable, Hashable, Sendable {
    public let machine: String
    public let gym: String

    public init(machine: String, gym: String) {
        self.machine = machine
        self.gym = gym
    }
}

public struct Session: Codable, Identifiable, Sendable {
    /// `YYYYMMDD`, with a letter suffix when there are two on one date.
    ///
    /// THE ID IS THE START DATE. He trains near midnight by choice and sessions
    /// routinely cross it (Sep 4 ran 23:26 to 00:13), so a session must not
    /// change identity halfway through.
    public let id: String
    public var split: Split
    /// Which exercise went first. The lead rotates every triplet, which is the
    /// organising idea of the programme, so it is recorded per session.
    public var lead: Exercise?
    public var gym: String
    /// The exercises he CHOSE for this day, in the order he put them in.
    ///
    /// Optional so documents written before the idle screen existed still
    /// decode; nil means "whatever the Plan constant says", which is what those
    /// sessions actually ran.
    public var plan: [Exercise]?
    public var startTs: Date
    public var endTs: Date?
    /// Soft delete. The day is hidden everywhere but nothing is destroyed, so
    /// it can come back. PURGING is a separate operation and is not built.
    public var deletedAt: Date?
    /// Last change to this session, for the sync merge.
    ///
    /// Without it, delete would propagate and RESTORE would not: a merge rule
    /// like "the copy with a deletedAt wins" is one-way by construction. With a
    /// timestamp the later edit wins whichever direction it went.
    public var updatedAt: Date?
    /// Frozen at the moment the day ended.
    ///
    /// Everything in it is derivable from `sets`, so this is a snapshot rather
    /// than a source. It is worth storing anyway: it is what the day WAS when he
    /// closed it, and it cannot drift if a set is edited or undone afterwards.
    public var summary: SessionSummary?
    /// SHORT QUERYABLE MARKS on the day - `new gym`, `short rest` - written
    /// by the MCP (GitHub #17) rather than typed as prose, so they can be
    /// counted. Optional so older documents decode.
    public var tags: [String]?
    /// WHAT THE DAY PLANNED AND DID NOT DO, as bare rows (GitHub #20). Before
    /// this a skip and a taken machine left no trace: the Oct 6 push skipped
    /// shoulder press and swapped incline barbell for incline DB, and the
    /// server could not tell either from an exercise never planned.
    public var skips: [Skip]?
    /// HIS BODYWEIGHT THAT DAY, in pounds, stamped when the session starts
    /// (2026-10-07: "add weight and log it with sets like gym"). Per session
    /// rather than per set, the way the gym is: it does not change mid-workout,
    /// and it is what a bodyweight set's load would need.
    public var bodyweight: Double?
}

/// One exercise the day planned and did not do. DATA ONLY: no reason field,
/// by his rule of Oct 6 ("only data, no reasons, no suggestions").
public struct Skip: Codable, Equatable, Sendable {
    public var machine: String
    public var at: Date
    /// Where it sat in the day's plan when it was dropped, from zero.
    public var slot: Int
    /// Set when the machine was TAKEN: what he did instead. Nil for a skip.
    public var replacedBy: String?

    public init(machine: String, at: Date, slot: Int, replacedBy: String? = nil) {
        self.machine = machine
        self.at = at
        self.slot = slot
        self.replacedBy = replacedBy
    }
}

public struct LiftSet: Codable, Identifiable, Sendable {
    public let id: UUID
    public let sessionId: String
    /// Order within the session. Explicit, not the array index.
    public var seq: Int
    public var exercise: Exercise
    public var weight: Double
    public var unit: Unit
    public var reps: Int
    /// Its own integer, never prose. He finishes sets this way ("6 clean + 2
    /// partials") and a note is unqueryable.
    public var partials: Int
    /// Seconds of rest BEFORE this set. Derived from the gap between presses, so
    /// it is never typed.
    ///
    /// Context, not a metric: record it, and draw no progression conclusion from
    /// it. Rest is observable but unpredictable and muddies any comparison built
    /// on it. Exclude outlier-rest sets from aggregates, keep them logged.
    public var restS: Int?
    /// Seconds under load, from LIFTING to COUNT. Tempo data nobody typed.
    public var durationS: Int?
    public var feel: Feel?
    public var note: String?
    /// WHEN THE SET ENDED. Not when the reps and feel were tapped in.
    ///
    /// Rest starts the moment the set ends and runs through the questions, so
    /// this is the origin every rest measurement uses. Timing it at `feel`
    /// instead would fold his tapping speed into the number.
    public var at: Date
    /// WHICH FIELDS HE WENT BACK AND CHANGED. Empty or absent for the sets that
    /// came out the way they went in, which is nearly all of them.
    ///
    /// A set used to be append-only in the strictest sense - written once at the
    /// moment it ended and never touched again - and the honest way to keep that
    /// true while still allowing a correction is to say, on the record, that a
    /// correction happened. The reading of a set and the trustworthiness of that
    /// reading are two different facts and both belong here.
    public var edited: [String]?
    /// When it was last changed, absent for a set that never was. The merge
    /// needs it: a union by id alone would keep whichever copy a server saw
    /// first, so an edit made on the phone would never reach the server.
    public var updatedAt: Date?
    /// The same marks as `Session.tags`, on one set: `shoulder click`.
    public var tags: [String]?

    public func wasEdited(_ field: String) -> Bool {
        edited?.contains(field) ?? false
    }
}

/// What a finished day amounted to.
public struct SessionSummary: Codable, Equatable, Sendable {
    public var sets: Int
    public var exercises: Int
    public var minutes: Int
    /// The heaviest set of each exercise, in the order they were done. The one
    /// line per exercise that is worth reading back later.
    public var best: [String]

    public init(sets: Int, exercises: Int, minutes: Int, best: [String]) {
        self.sets = sets
        self.exercises = exercises
        self.minutes = minutes
        self.best = best
    }
}

/// WHERE HE WAS LOOKING. Deliberately not part of the machine.
///
/// The machine already survives being killed - `state` is written to disk with
/// the document - so a session comes back mid set. What did not survive was
/// everything around it: which screen was up, which day was open, where the list
/// was scrolled to. Those are view state, and a seventh machine state for
/// "reading history" would be wrong for the reasons `RecentScreen` gives.
///
/// So it is its own tiny record, on its own, and nothing in the machine reads it.
public struct Place: Codable, Equatable, Sendable {
    public enum Screen: String, Codable, Sendable {
        /// Whatever the machine says - idle, or a session in progress.
        case machine
        case recent
        case plan
    }

    public var screen: Screen = .machine
    /// Which recent days are expanded. MORE THAN ONE AT A TIME: comparing this
    /// leg day against the last one is the reason to be on that screen at all,
    /// and a list that closes what you were reading to show you the next thing
    /// cannot do it.
    ///
    /// An array rather than a `Set` so it is `Codable` without ceremony, and in
    /// the order he opened them. Documents written before this field existed
    /// simply decode it as nil.
    public var openDays: [String]?
    /// The split he arrived asking about, if he came in through the `last legs`
    /// button rather than by browsing.
    ///
    /// Everything that is NOT this split is dimmed while it is set, which is how
    /// "highlight the leg days" is done without touching the card tint - a day
    /// is one object and its surface holds still, so the emphasis has to come
    /// from the days around it instead.
    public var highlight: Split?
    /// The day to bring back into view. AN ANCHOR, NOT AN OFFSET: a stored pixel
    /// offset restores before the content has laid out and lands somewhere else,
    /// and it goes wrong again the moment the list changes length. A day id
    /// means the same thing whatever happens above it.
    public var anchorDay: String?

    public init() {}
}

/// One exercise within a finished day, with every set it took.
///
/// The unit of the recent screen. Grouping by exercise rather than listing sets
/// flat is what makes a 41 set day readable: `Store.breakdown` builds these.
public struct DayLine: Identifiable, Sendable {
    /// The machine name. Unique within a day, because the sets are grouped by it.
    public var id: String { machine }
    public let machine: String
    public let sets: [LiftSet]

    public init(machine: String, sets: [LiftSet]) {
        self.machine = machine
        self.sets = sets
    }

    /// The heaviest set, ties broken by reps. What the day is remembered for.
    public var top: LiftSet? {
        sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }
}

/// A weight as it reads, WITHOUT losing half a pound.
///
/// This was `Int(weight)`, which silently truncated: the 12.5lb dumbbell laterals
/// he has been doing since Sep 6 rendered as `12`, and there is no way to tell
/// that from a real 12. Dumbbells come in half pounds, so the fraction is real
/// data and not a rounding artefact. Whole numbers still read as whole numbers.
public func weightText(_ weight: Double) -> String {
    weight == weight.rounded() ? String(Int(weight)) : String(format: "%g", weight)
}

/// THE WEIGHT WITH ITS QUARTERS AS ONE GLYPH, for the giant number only (his
/// ask, 2026-10-11): `102.5` is five characters at hero size and squeezed the
/// battery and the clock; `102` + one-half is four, and reads as a plate. Any
/// other fraction falls back to `weightText`. Logs and the CSV keep decimals.
public func compactWeightText(_ weight: Double) -> String {
    let whole = weight.rounded(.down)
    let frac = weight - whole
    let glyph: String
    switch frac {
    case ..<0.001: return weightText(weight)
    case 0.24..<0.26: glyph = "\u{00BC}"
    case 0.49..<0.51: glyph = "\u{00BD}"
    case 0.74..<0.76: glyph = "\u{00BE}"
    default: return weightText(weight)
    }
    return (whole == 0 ? "" : String(Int(whole))) + glyph
}

public extension LiftSet {
    /// The set itself: `95x8`, `bwx8`, `45x8+2p`.
    ///
    /// NO SPACES AROUND THE `x`. A set is one token, not three words, and the
    /// spaced form made a line of them read as a list of separate numbers. This
    /// is the one place the format is decided, so the between-set history, the
    /// recent screen and the frozen summary cannot drift apart.
    var label: String {
        "\(weightLabel)x\(reps)" + (partials > 0 ? "+\(partials)p" : "")
    }

    /// Rest taken BEFORE this set, as `3:00`. Nil when there was none - the
    /// first set of a session has nothing to have rested from.
    var restLabel: String? {
        restS.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
    }

    /// Time under load, as `48s`. Nil for every backfilled set: the health log
    /// never recorded it, and an invented number would be worse than a gap.
    var loadLabel: String? {
        durationS.map { "\($0)s" }
    }

    /// How the weight reads in a log line. `bw` for bodyweight, never `0`.
    var weightLabel: String {
        switch unit {
        case .bodyweight: return bodyweightText(weight, machine: exercise.machine)
        case .platesPerSide: return "\(weightText(weight))/side"
        case .lb: return Shown.number(weight, machine: exercise.machine)
        }
    }
}

/// A bodyweight set's weight as it reads: `bw`, or `bw+25` with weight ADDED
/// (2026-10-11). On a bw set `weight` is the added load, 0 when nothing.
/// Negative is ASSISTED - the machine that takes weight off - and reads `bw-40`.
public func bodyweightText(_ added: Double, machine: String) -> String {
    if added > 0 { return "bw+" + Shown.number(added, machine: machine) }
    if added < 0 { return "bw-" + Shown.number(-added, machine: machine) }
    return "bw"
}

public struct Run: Codable, Identifiable, Sendable {
    /// Same `YYYYMMDD` scheme, letter suffix per segment, so the four segments
    /// inside the Aug 8 outing are 20260808a through d.
    public let id: String
    public var date: Date
    public var distanceM: Double
    public var paceSPerKm: Double?
    public var elevM: Double?
    public var note: String?
}

/// Everything, in one document.
///
/// One file rather than three, for the reason teca learned: a partial cache can
/// disagree with itself. At roughly 3000 rows a year this loads in full and
/// every question the between-set screen asks is a filter over these arrays.
public struct Document: Codable, Sendable {
    public init() {}

    public var sessions: [Session] = []
    public var sets: [LiftSet] = []
    public var runs: [Run] = []
    /// Session ids that have been used and thrown away. NEVER HANDED OUT AGAIN.
    ///
    /// The phone forgets a removed day entirely - see `Store.forgetDeleted` -
    /// which left `mintSessionId` counting zero sessions for a date it had
    /// already used. It minted `20260908` a second time, and because sets union
    /// by id, the real leg day inherited 23 test sets the SERVER still held
    /// under that id. Forgetting the contents of a day is fine; forgetting that
    /// the id was spent is not.
    ///
    /// Optional so documents written before this field existed still decode.
    public var retired: [String]?
    /// EXERCISES HE ADDED HIMSELF, on top of the constant.
    ///
    /// The constant in `Plan` is everything he had a number for on 2026-09-08,
    /// and a gym is not a fixed list: the reverse pec dec turned up on Sep 13
    /// and had to go in the ctx inbox as prose because the app had no row for
    /// it. Anything added here behaves exactly like a constant one - it is
    /// switched off by default, it is dragged in when he wants it, and it
    /// carries its own weight forward.
    ///
    /// It lives in the DOCUMENT rather than in the app's defaults so it syncs,
    /// backs up and restores with everything else. Optional so older documents
    /// still decode.
    public var catalog: [CustomExercise]?
    /// WHAT CLAUDE SAYS THE NEXT TIME SHOULD BE, per exercise (GitHub #17).
    /// Written by the MCP's `target`, read at READY, so the session in his
    /// hand and the chat he planned it in say the same number.
    public var targets: [Target]?
    /// PRESET DAYS - legs A, B, C - as orders only, weights defaulting to
    /// last time. One that has been PUSHED becomes the idle screen's proposal
    /// for its split until a day of that split is done.
    public var plans: [SavedPlan]?
    /// THE GYMS, by id (2026-10-11). Every record's `gym` field holds a gym's
    /// ID; this is where the id gets its name. See `Gym`.
    public var gyms: [Gym]?
    /// Bumped when the shape changes. Present from v1 so that a future reader
    /// never has to guess what it is looking at.
    public var version: Int = 1
}

/// A GYM: an id the records join on, and the name he sees (his ask,
/// 2026-10-11: "gym has ids in the background hidden from the user, tables join
/// on the id, and renaming is trivial after that").
///
/// THE ID OF EVERY GYM THAT EXISTED BEFORE THIS IS ITS NAME. Sessions, sets,
/// plans and targets already carry the gym as a string, so those strings simply
/// became ids - `Main Gym` is the id `Main Gym` - and no record was rewritten.
/// A gym with no entry here is shown by its id. New gyms get a generated id, so
/// a rename is one edit to this record and never touches a set.
///
/// Synced like the catalog: union by id, the later `updatedAt` wins, removal is
/// a tombstone so it travels.
public struct Gym: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(id: String, name: String, updatedAt: Date = Date(), deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

/// ONE EXERCISE HE ADDED, and everything the app needs to offer it.
///
/// Identified by its NAME, lowercased, because that is what a set record keys
/// on - `Exercise` is `(machine, gym)` and always has been. Two devices adding
/// "reverse pec dec" independently are adding the same exercise, and a UUID
/// each would make them two.
public struct CustomExercise: Codable, Sendable, Identifiable, Equatable {
    public var id: String { machine.lowercased() }
    public var machine: String
    public var split: Split
    /// What it starts at, the first time. After that the last session's weight
    /// carries forward like anything else.
    public var weight: Double
    public var unit: Unit
    /// Which SF Symbol it uses when it has no drawing. A name, unchecked on the
    /// way in: a document written by a newer build can hold a symbol this one
    /// has never heard of, and an unknown symbol draws as nothing, so the
    /// reader checks it against what it knows and falls back to the guess.
    public var glyph: String
    /// WHICH DRAWING, if he picked one. The constant's exercises are matched to
    /// own art by a curated table; one he adds himself has no entry in
    /// that table, so it names its drawing here instead. Optional because most
    /// of them will not have one - the dataset is 293 exercises, not all of
    /// them - and a glyph is a perfectly good answer.
    public var art: String?
    public var createdAt: Date
    public var updatedAt: Date
    /// Removed, and kept as a tombstone so the removal can travel. Sets that
    /// already reference it are untouched: the exercise stops being OFFERED, it
    /// does not stop having happened.
    public var deletedAt: Date?

    public init(machine: String, split: Split, weight: Double, unit: Unit,
                glyph: String, art: String? = nil,
                createdAt: Date = Date(), updatedAt: Date = Date(),
                deletedAt: Date? = nil) {
        self.machine = machine
        self.split = split
        self.weight = weight
        self.unit = unit
        self.glyph = glyph
        self.art = art
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

// MARK: - Derived, never stored

extension Document {
    /// Days since the last session of the same split.
    ///
    /// COMPUTED, never a column. Storing it would mean a value that silently
    /// goes stale the moment anything is inserted behind it.
    public func gapDays(before session: Session) -> Int? {
        let earlier = sessions
            // LIVE DAYS ONLY. A removed day is not a previous day, and counting
            // them had the Sep 8 leg session reading `0d since legs` - the day
            // before it was one of that morning's deleted test sessions.
            // `Store.daysSinceSameSplit` was fixed for this; this one was not.
            .filter { $0.deletedAt == nil }
            .filter { $0.split == session.split && $0.startTs < session.startTs }
            .max(by: { $0.startTs < $1.startTs })
        guard let earlier else { return nil }
        return Calendar.current.dateComponents([.day], from: earlier.startTs, to: session.startTs).day
    }

    /// The same exercise at the same weight, last time it was done.
    /// This is the top line of the between-set screen.
    public func lastTime(_ exercise: Exercise, weight: Double) -> LiftSet? {
        sets.filter { $0.exercise == exercise && $0.weight == weight }
            .max(by: { $0.at < $1.at })
    }

    /// Most reps ever at this exact weight, and when.
    public func bestEver(_ exercise: Exercise, weight: Double) -> LiftSet? {
        sets.filter { $0.exercise == exercise && $0.weight == weight }
            .max(by: { $0.reps < $1.reps })
    }
}

/// A target for one exercise at one gym, set from a chat (GitHub #17).
///
/// Keyed `machine@gym`, lowercased, so a second target for the same exercise
/// replaces the first rather than standing beside it. It stops showing once a
/// day with that exercise has been done after it was set: a target is about
/// the NEXT time, and the next time has happened.
public struct Target: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var exercise: Exercise
    public var weight: Double
    public var reps: Int
    public var note: String?
    public var updatedAt: Date
    public var deletedAt: Date?

    public init(exercise: Exercise, weight: Double, reps: Int, note: String? = nil,
                updatedAt: Date = Date(), deletedAt: Date? = nil) {
        self.id = "\(exercise.machine)@\(exercise.gym)".lowercased()
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.note = note
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}

/// A preset day: a split and an ORDER of exercises, nothing else (GitHub #17).
///
/// Order only, because weights default to last time everywhere in this app
/// and a plan that carried its own would go stale the first week. `pushedAt`
/// is when a chat sent it to the phone.
public struct SavedPlan: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var split: Split
    public var name: String
    public var exercises: [String]
    public var pushedAt: Date?
    public var updatedAt: Date
    public var deletedAt: Date?
}
