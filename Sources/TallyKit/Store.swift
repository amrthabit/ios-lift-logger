import Foundation
import SwiftUI

/// The document on disk, and the live state of a session in progress.
///
/// WRITES ARE SYNCHRONOUS AND IMMEDIATE. No debounce, no "save on background".
/// A notification action handler gets roughly 30 seconds of runtime and may be
/// running in a process iOS launched purely to serve that tap, so anything not
/// written by the time the handler returns is a set he did and the app forgot.
@MainActor
public final class Store: ObservableObject {
    /// One store per process.
    ///
    /// The App Intents behind the Live Activity buttons run in the app's
    /// process and need to reach the same state the UI does. The first build
    /// created a fresh `Store()` inside the notification handler, which worked
    /// only because it re-read from disk every time; a shared instance is what
    /// makes the intent and the screen the same object.
    public static let shared = Store()

    @Published public internal(set) var doc = Document()
    @Published public var state: Machine = .idle(.push, plan: [])

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tally.v1.json")
    }()

    /// The day held under the spotlight, if any.
    ///
    /// TRANSIENT, and deliberately not in `Place`. Everything else about where
    /// he was looking survives a kill because coming back to it is useful;
    /// coming back into a full screen takeover he opened by accident yesterday
    /// is not. It also lives in the STORE rather than in `RecentScreen` because
    /// the overlay has to be drawn above `ContentView`'s padding to reach the
    /// edges of the screen, and only `ContentView` is outside that padding.
    @Published public var spotlight: String?
    /// When the next set's weight last changed BY ITSELF, so the screen can
    /// flash it. Only edit sync sets this: a change he did not make by hand
    /// must be seen, or the next set goes up at a weight he did not choose.
    @Published public var weightFlash: Date?
    /// The last set that beat his history, as a line to flash. A new value per
    /// record, so the screen sees every one even when two read the same.
    public struct RecordFlash: Equatable, Sendable {
        public let id: UUID
        public let text: String
    }
    @Published public var recordFlash: RecordFlash?
    /// THE PILL HE LAST TAPPED on the idle row, A, B or custom. Only a TIE
    /// breaker: a pill lights because the list matches it, and this says which
    /// one when two match - custom made from A holds A's exercises, and he
    /// tapped custom. In memory only.
    @Published public var chosenSlot: String?
    /// AN EXERCISE PANEL OPENED FROM OUTSIDE A SESSION - the info sheet's
    /// exercise list (2026-10-07). In the Store for the spotlight's reason:
    /// only ContentView's top level is outside the padding the blur needs.
    @Published public var panel: Exercise?
    /// The set whose detail is open over the screen. Drawn at ContentView's top
    /// level like `panel`, for the same reason: only there can it reach the edges.
    @Published public var setDetail: LiftSet?
    /// Machines he called taken, and when. In memory only: by tomorrow every
    /// machine is free again, so there is nothing here worth keeping.
    public var recentlyTaken: [String: Date] = [:]

    /// Where he was looking. See `Place` - view state, not machine state.
    ///
    /// ITS OWN FILE, and written on its own. Scroll and screen changes are far
    /// more frequent than document changes, and routing them through `save()`
    /// would rewrite the whole training log every time a list moved.
    @Published public var place = Place()

    private let placeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("tally.place.v1.json")
    }()

    public func savePlace() {
        if let data = try? JSONEncoder().encode(place) {
            try? data.write(to: placeURL, options: .atomic)
        }
    }

    private let stateURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("tally.state.v1.json")
    }()

    public init() {
        load()
        closeOrphans()
        // Before anything syncs, so wreckage is never pushed back up.
        let cleaned = pruneStraySets(doc)
        if cleaned.sets.count != doc.sets.count {
            doc = cleaned
            save()
        }
        // A stored idle from an older build may carry a stale proposal, and a
        // fresh install has none at all.
        if case .idle(_, let plan) = state, openSession == nil, plan.isEmpty {
            state = Store.freshIdle(after: doc)
            adoptDefaultPreset()
        }
    }

    /// Sessions the machine is not in and can never get back to.
    ///
    /// IDLE PLUS AN OPEN SESSION IS A CONTRADICTION. The state is written to
    /// disk with the document, so a session genuinely interrupted - the app
    /// killed mid-set - comes back as `.ready` or `.lifting` and is untouched by
    /// this. Only a session left open while the machine says IDLE is
    /// unreachable, and that pairing is precise enough to act on.
    ///
    /// They came from undo: `startSession` appended a session and undo restored
    /// the state without removing it, so every undone start stranded one. That
    /// hole is fixed at the source now, but three were already on the phone by
    /// then, and `openSession` answering for one of them is what made the day
    /// buttons stop responding. This heals a document that already has them
    /// rather than requiring a wipe.
    ///
    /// TOMBSTONED, not erased, because they have already synced: see
    /// `forgetDeleted` for why a local delete alone would not stick.
    private func closeOrphans() {
        guard case .idle = state else { return }
        let now = Date()
        var found = false
        for index in doc.sessions.indices
        where doc.sessions[index].endTs == nil && doc.sessions[index].deletedAt == nil {
            doc.sessions[index].deletedAt = now
            doc.sessions[index].updatedAt = now
            found = true
        }
        if found { save() }
    }

    public func load() {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Document.self, from: data) {
            doc = decoded
        }
        if let data = try? Data(contentsOf: stateURL),
           let decoded = try? JSONDecoder().decode(Machine.self, from: data) {
            state = decoded
        }
        if let data = try? Data(contentsOf: placeURL),
           let decoded = try? JSONDecoder().decode(Place.self, from: data) {
            place = decoded
        }
        // Whatever the document says about hand-picked icons, said once, here.
        rememberGlyphs()
    }

    public func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Pretty printed on purpose. It is a few kilobytes, it will be read by a
        // human at some point, and it is the thing phase 2 syncs.
        if let data = try? encoder.encode(doc) { try? data.write(to: url, options: .atomic) }
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: stateURL, options: .atomic) }
    }

    /// The proposal to sit in idle with: the day that did not happen most
    /// recently, and that day's first exercise.
    static func freshIdle(after doc: Document) -> Machine {
        let split: Split
        switch doc.sessions.filter({ $0.deletedAt == nil }).last?.split {
        case .push: split = .pull
        case .pull: split = .legs
        case .legs: split = .push
        case nil: split = .push
        }
        let gym = Store.currentGym(in: doc)
        return .idle(split, plan: proposal(for: split, gym: gym, from: doc))
    }

    /// Included first, excluded after, each group keeping its own order.
    ///
    /// Run after every toggle and every drag, so an excluded exercise always
    /// sinks out of the working part of the list instead of leaving a hole in
    /// the middle of the day. A STABLE partition: dragging among the included
    /// rows is preserved exactly, only the in/out boundary moves.
    public static func settle(_ plan: [PlanItem]) -> [PlanItem] {
        plan.filter(\.included) + plan.filter { !$0.included }
    }

    /// The starting proposal: every exercise for the day, all switched on, in
    /// the order the constant lists them. He edits from here.
    static func proposal(for split: Split, gym: String) -> [PlanItem] {
        proposal(for: split, gym: gym, from: nil)
    }

    /// The starting proposal for a day: LAST TIME, if there was one.
    ///
    /// The Plan constant is only the answer for a split he has never done. Once
    /// there is a previous day of the same split, that day's exercises, order
    /// and weights are the proposal - because his numbers climb, and a constant
    /// baked in months ago would keep suggesting a weight he has left behind.
    ///
    /// The WEIGHT taken is the FIRST set of each exercise, not the top set. He
    /// ramps: the Sep 4 squats went 95, 95, 115, 135, 150, 135, so the number he
    /// wants when he walks up to the bar is where he started, not where he
    /// finished.
    ///
    /// Anything in the constant that he did not do last time is still offered,
    /// excluded, at the bottom - so dropping an exercise once does not delete it.
    /// EVERY EXERCISE AVAILABLE FOR A SPLIT: the constant, then the ones he
    /// added himself, switched off behind it.
    ///
    /// One place, because there are four screens that ask this question and a
    /// custom exercise that appears on three of them is worse than one that
    /// appears on none.
    public static func menu(for split: Split, gym: String, from doc: Document?) -> [PlanItem] {
        var rows = Plan.day(for: split, gym: gym)
        for added in (doc?.catalog ?? [])
        where added.split == split && added.deletedAt == nil
            && !rows.contains(where: { $0.config.exercise.machine.lowercased() == added.id }) {
            rows.append(PlanItem(
                config: SetConfig(exercise: Exercise(machine: added.machine, gym: gym),
                                  weight: added.weight, unit: added.unit),
                included: false))
        }
        return rows
    }

    /// THE PROPOSAL, with a pushed plan on top when there is one.
    ///
    /// A plan pushed from a chat (GitHub #17) wins until a day of that split
    /// has been done after it: it was sent for the next legs day, and once
    /// that day happened the usual rule - last time's order - is right again.
    /// Its exercises come first, in its order, switched on; everything else is
    /// off but there, exactly as with any other proposal.
    static func proposal(for split: Split, gym: String, from doc: Document?) -> [PlanItem] {
        let base = baseProposal(for: split, gym: gym, from: doc)
        guard let doc, let plan = pushedPlan(for: split, in: doc) else { return base }
        var rows: [PlanItem] = plan.exercises.compactMap { name in
            base.first { $0.config.exercise.machine == name }
                .map { PlanItem(config: $0.config, included: true) }
        }
        guard !rows.isEmpty else { return base }
        for item in base where !rows.contains(where: {
            $0.config.exercise.machine == item.config.exercise.machine
        }) {
            rows.append(PlanItem(config: item.config, included: false))
        }
        return rows
    }

    /// The plan pushed for this split, if no day of it has happened since.
    public static func pushedPlan(for split: Split, in doc: Document) -> SavedPlan? {
        let pushed = (doc.plans ?? [])
            .filter { $0.split == split && $0.deletedAt == nil && $0.pushedAt != nil }
            .max { ($0.pushedAt ?? .distantPast) < ($1.pushedAt ?? .distantPast) }
        guard let pushed, let at = pushed.pushedAt else { return nil }
        let doneSince = doc.sessions.contains {
            $0.split == split && $0.deletedAt == nil && $0.startTs > at
        }
        return doneSince ? nil : pushed
    }

    static func baseProposal(for split: Split, gym: String, from doc: Document?) -> [PlanItem] {
        let constant = menu(for: split, gym: gym, from: doc).map(\.config)
        let last = lastStart(in: doc, gym: gym)
        // The constant's weight only for an exercise he has never done.
        func weighed(_ config: SetConfig) -> SetConfig {
            guard let done = last[config.exercise.machine] else { return config }
            // ON THE GRID OF THE UNIT IT IS SHOWN IN: 135lb last time, shown in
            // kilos, starts at 60kg, not 61.25 (his fuzz test, 2026-10-08).
            let start = done.1 == .lb && Shown.inKg(config.exercise.machine)
                ? Stepper.snapped(done.0, ladder: .kilos) : done.0
            return SetConfig(exercise: config.exercise, weight: start, unit: done.1)
        }
        guard let doc,
              let previous = doc.sessions
                .filter({ $0.split == split && $0.endTs != nil && $0.deletedAt == nil })
                .max(by: { $0.startTs < $1.startTs }),
              let order = previous.plan, !order.isEmpty
        else {
            // No history for this split: use the constant's own on/off flags,
            // which are the five of the day plus everything else available.
            return menu(for: split, gym: gym, from: doc)
                .map { PlanItem(config: weighed($0.config), included: $0.included) }
        }

        var rows: [PlanItem] = order.map { exercise in
            let fallback = constant.first { $0.exercise.machine == exercise.machine }
            return PlanItem(
                config: weighed(SetConfig(
                    exercise: Exercise(machine: exercise.machine, gym: gym),
                    weight: fallback?.weight ?? 0,
                    unit: fallback?.unit ?? .lb)),
                included: true)
        }
        // Everything he did not do last time, still available, switched off.
        for item in menu(for: split, gym: gym, from: doc) where !rows.contains(where: {
            $0.config.exercise.machine == item.config.exercise.machine
        }) {
            rows.append(PlanItem(config: weighed(item.config), included: false))
        }
        return rows
    }

    /// WHERE HE STARTED each exercise the last time he actually DID it: the
    /// first set of the latest live session that has a set of it.
    ///
    /// Not "the first set of the previous day of this split", which is what it
    /// was. A day that listed an exercise without doing it - the Oct 6 MCP test
    /// session, one set and no laterals - made that row fall through to the
    /// Plan constant, and laterals were proposed at 12.5 after thirteen sets at
    /// 15 (GitHub #18). The order still comes from the previous day; the weight
    /// comes from the exercise.
    ///
    /// AT THIS GYM FIRST: exercise identity is `(machine, gym)`, and a stack at
    /// one gym is not a stack at another. At a gym where he has never done it,
    /// any gym's number is a better first guess than the constant.
    static func lastStart(in doc: Document?, gym: String? = nil) -> [String: (Double, Unit)] {
        guard let doc else { return [:] }
        let started = Dictionary(
            doc.sessions.filter { $0.deletedAt == nil }.map { ($0.id, $0.startTs) },
            uniquingKeysWith: { a, _ in a })
        func latest(_ sets: [LiftSet]) -> [String: (Double, Unit)] {
            var best: [String: (start: Date, seq: Int, set: LiftSet)] = [:]
            for set in sets {
                guard let start = started[set.sessionId] else { continue }
                let machine = set.exercise.machine
                if let held = best[machine],
                   held.start > start || (held.start == start && held.seq <= set.seq) { continue }
                best[machine] = (start, set.seq, set)
            }
            return best.mapValues { ($0.set.weight, $0.set.unit) }
        }
        let anywhere = latest(doc.sets)
        guard let gym else { return anywhere }
        return anywhere.merging(latest(doc.sets.filter { $0.exercise.gym == gym })) { _, here in here }
    }

    // MARK: - Targets from a chat (GitHub #17)

    /// The target set for this exercise, while it is still about the NEXT
    /// time: hidden once a day other than the open one has done the exercise
    /// after the target was set.
    public func target(for exercise: Exercise) -> Target? {
        guard let target = (doc.targets ?? []).first(where: {
            $0.exercise == exercise && $0.deletedAt == nil
        }) else { return nil }
        let open = openSession?.id
        let live = Set(liveSessions.map(\.id))
        let doneSince = doc.sets.contains {
            $0.exercise == exercise && $0.sessionId != open
                && live.contains($0.sessionId) && $0.at > target.updatedAt
        }
        return doneSince ? nil : target
    }

    // MARK: - Progression

    /// The top set of one exercise on one day.
    public struct TopSet: Identifiable, Sendable {
        public var id: String            // the session it belongs to
        public var date: Date
        public var weight: Double
        public var reps: Int
        public var unit: Unit
        /// For the kg display (see `Shown`).
        public var machine: String = ""

        /// What is actually being tracked. For anything loaded, that is the
        /// WEIGHT; for a bodyweight movement there is no weight to move, so
        /// progress is REPS and plotting the load would draw a flat line at zero.
        public var value: Double { unit == .bodyweight ? Double(reps) : weight }

        public var label: String {
            // ADDED WEIGHT SHOWS (2026-10-11): `bw+25x8`, not `bwx8`.
            unit == .bodyweight ? "\(TallyKit.bodyweightText(weight, machine: machine))x\(reps)"
                : "\(unit == .lb ? Shown.number(weight, machine: machine) : weightText(weight))x\(reps)"
        }
    }

    /// Top set per session for one exercise, oldest first.
    ///
    /// THE TOP SET, NOT THE VOLUME. Tonnage is an anti-feature in SPEC and the
    /// reason is in there: a light high-rep day outweighs a heavy one, so the
    /// chart would call his easiest session his best. Estimated 1RM is out for
    /// its own reason - it is a number he never lifted.
    ///
    /// The top set is how he already talks about this: "150x8 NEW 8RM, beats the
    /// Aug 5 top of 145x8". Heaviest, ties broken by reps, which is the same
    /// rule the frozen day summary uses.
    public func progression(of exercise: Exercise, limit: Int = 10) -> [TopSet] {
        let live = Set(liveSessions.map(\.id))
        var best: [String: TopSet] = [:]
        for set in doc.sets where set.exercise == exercise && live.contains(set.sessionId) {
            let candidate = TopSet(id: set.sessionId, date: set.at, weight: set.weight,
                                   reps: set.reps, unit: set.unit, machine: set.exercise.machine)
            guard let held = best[set.sessionId] else { best[set.sessionId] = candidate; continue }
            if (set.weight, set.reps) > (held.weight, held.reps) { best[set.sessionId] = candidate }
        }
        return best.values.sorted { $0.date < $1.date }.suffix(limit)
    }

    /// HOW LONG HE RESTS ON THIS EXERCISE, from his own log.
    ///
    /// The rest pill is coloured against a target, and that target used to be a
    /// flat 180 seconds for everything. His log says that is wrong by a factor
    /// of five: the measured target runs from 39 seconds on captains chair knee
    /// raises and 93 on rear delt flyes to 196 on machine flyes, while the big
    /// lifts - squat, barbell row, dips, RDL, incline barbell - all sit within a
    /// second or two of three minutes.
    ///
    /// So a third of the list was being told it had BARELY RESTED, in the
    /// hardest colour on the scale, every single time - 66 seconds of calf rest
    /// against a 180 target scores 0.37. A scale that says the same thing about
    /// every set of an exercise is carrying no information about it.
    ///
    /// THE SAME RULE THE WEIGHTS ALREADY FOLLOW. "Defaults come from LAST TIME,
    /// not from the constant" is in SPEC for what the idle screen proposes, and
    /// this is that rule applied to rest: the app measures him rather than
    /// asking him to describe himself. Nothing to configure, nothing to keep up
    /// to date, and it moves on its own as his training does.
    ///
    /// THE MEDIAN, NOT THE MEAN. `restS` is a gap between two presses, so it
    /// catches whatever happened in between, and `LiftSet.restS` says what to do
    /// about that in the model: exclude outlier-rest sets from aggregates, keep
    /// them logged. The median does most of that on its own.
    ///
    /// THE WINDOW IS A GUARD FOR LATER, NOT A CLEANUP OF NOW, and that is worth
    /// writing down because the first version of this was built on a misreading.
    /// Counting every set in the FILE suggested a log full of one and two second
    /// rests and of forty minute ones, so the floor was set at 20 seconds - and
    /// it threw away two thirds of the incline barbell history. Every one of
    /// those came from DELETED sessions: the removed backfill and the discarded
    /// days, tombstoned rather than erased, and counted because nothing said not
    /// to. Filtered to live sessions the log holds 119 rests, the shortest 10
    /// seconds and the longest under ten minutes, and the window excludes
    /// exactly none of them.
    ///
    /// So it is here for the drive home that has not been logged yet, and the
    /// floor is 10 rather than 20 because a short rest on an accessory is REAL -
    /// it is the whole reason this is per exercise - and a floor reaching up into
    /// genuine rests would flatter every one of them back toward the middle.
    ///
    /// Under `minimum` real rests there is no answer worth giving and it falls
    /// back to the flat target, which is also what a brand new exercise gets.
    public func restTarget(for machine: String) -> Int {
        let live = Set(liveSessions.map(\.id))
        let rests = doc.sets
            .filter { $0.exercise.machine == machine && live.contains($0.sessionId) }
            .compactMap(\.restS)
            .filter { Store.restWindow.contains($0) }
            .sorted()
        guard rests.count >= Store.restMinimum else { return Store.restFallback }
        let middle = rests.count / 2
        // Even counts take the lower of the two middles rather than averaging
        // them. These are seconds off a wall clock, and a whole one he actually
        // rested is a better answer than a half second he never did.
        return rests.count.isMultiple(of: 2) ? rests[middle - 1] : rests[middle]
    }

    /// What counts as a rest at all. Below the floor is the gap between two taps
    /// rather than a rest; above it he has stopped training rather than rested
    /// longer. Nothing in the live log is outside it today.
    nonisolated static let restWindow = 10...1200
    /// Fewer real rests than this and his own number would be noise.
    nonisolated static let restMinimum = 3
    /// The answer for an exercise with no history, and the app's old answer for
    /// everything. Three minutes is where his big lifts actually sit, so it is
    /// the right thing to not know.
    public nonisolated static let restFallback = 180

    /// EVERY SET AS CSV (GitHub #16): the release build's only backup, and a
    /// way out of the app for either build.
    ///
    /// One row per set, live sessions only, oldest first. Dates are ISO 8601
    /// here even though the sync wire uses floats: this file is for people and
    /// spreadsheets, and a float of seconds since 2001 is for neither.
    public func csv() -> String {
        let sessions = Dictionary(liveSessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let iso = ISO8601DateFormatter()
        iso.timeZone = .current
        func field(_ value: String) -> String {
            value.contains(where: { ",\"\n".contains($0) })
                ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                : value
        }
        var lines = ["session,date,split,gym,exercise,seq,weight,unit,reps,partials,"
                     + "rest_s,duration_s,feel,edited,at"]
        for set in doc.sets.sorted(by: { $0.at < $1.at }) {
            guard let session = sessions[set.sessionId] else { continue }
            let row: [String] = [
                set.sessionId, iso.string(from: session.startTs), session.split.rawValue,
                gymName(session.gym), set.exercise.machine, "\(set.seq)", weightText(set.weight),
                set.unit.rawValue, "\(set.reps)", "\(set.partials)",
                set.restS.map(String.init) ?? "", set.durationS.map(String.init) ?? "",
                set.feel?.rawValue ?? "", (set.edited ?? []).joined(separator: " "),
                iso.string(from: set.at),
            ]
            lines.append(row.map(field).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A finished day as PLAIN TEXT, for the clipboard.
    ///
    /// The same shape the screen draws - header, then an exercise at a time with
    /// its rests between its sets - because the point of copying a day is to
    /// paste it somewhere that is not this app, usually `~/health`, and a format
    /// he has to re-read is one he will rewrite by hand instead.
    ///
    /// A screenshot carries the same day as a picture. This is the version that
    /// can be searched, diffed and edited.
    public func text(for session: Session) -> String {
        // REWRITTEN TO READ ON ITS OWN (his ask, 2026-10-11): every number
        // labelled, the unit said, the session id called that rather than
        // passing for a second date, what changed since last time, and PRs
        // marked. Pasted into a chat or a note, it needs no app to explain it.
        func stamp(_ d: Date, _ format: String) -> String {
            let f = DateFormatter()
            f.dateFormat = format
            return f.string(from: d).lowercased()
        }
        func pct(_ x: Double) -> String { String(format: "%@%.1f%%", x >= 0 ? "+" : "", x * 100) }

        let exercises = breakdown(of: session)
        let sets = exercises.reduce(0) { $0 + $1.sets.count }
        let moved = exercises.flatMap(\.sets).filter { $0.unit == .lb }
            .reduce(0) { $0 + $1.weight * Double($1.reps) }

        var out: [String] = []
        var when = "\(session.split.rawValue.uppercased()), \(stamp(session.startTs, "EEEE MMM d yyyy, h:mm a"))"
        if let end = session.endTs { when += " to \(stamp(end, "h:mm a"))" }
        if let minutes = session.summary?.minutes
            ?? session.endTs.map({ Int($0.timeIntervalSince(session.startTs) / 60) }) {
            when += " (\(minutes) min)"
        }
        out.append(when)
        var place = "gym: \(gymName(session.gym))"
        if let body = session.bodyweight { place += ", bodyweight: \(weightText((body * 10).rounded() / 10)) lb" }
        out.append(place)
        let kilos = exercises.contains { Shown.inKg($0.machine) }
        out.append("weights in lb\(kilos ? " unless marked kg" : ""), each set as weight x reps")
        out.append("\(sets) sets across \(exercises.count) exercises"
                   + (moved > 0 ? ", \(weightText(moved.rounded())) lb moved" : ""))
        if let strength = strength(of: session) {
            out.append("strength: \(pct(strength.change)) against the e1rm expected")
        }
        out.append("session id: \(session.id)")

        for line in exercises {
            out.append("")
            let unit = Shown.inKg(line.machine) ? "kg" : "lb"
            let records = line.sets.compactMap { record(for: $0) }
            out.append(line.machine.uppercased()
                       + (Shown.inKg(line.machine) ? " (kg)" : "")
                       + (records.isEmpty ? "" : "  - PR"))
            let day = liftDay(session: session, machine: line.machine)
            if let best = day.best {
                var e = "  e1rm today: \(Shown.number(best.rounded(), machine: line.machine)) \(unit)"
                if let expected = day.expected, let change = day.surprise {
                    e += ", expected \(Shown.number(expected.rounded(), machine: line.machine)) \(unit) (\(pct(change)))"
                }
                out.append(e)
            }
            if let previous = lastTime(of: line.machine, before: session) {
                var then = "  vs last time (\(stamp(previous.startTs, "EEE MMM d"))):"
                var parts: [String] = []
                if let before = liftDay(session: previous, machine: line.machine).best, let now = day.best, before > 0 {
                    parts.append("e1rm \(Shown.number(before.rounded(), machine: line.machine)) -> "
                                 + "\(Shown.number(now.rounded(), machine: line.machine)) (\(pct(now / before - 1)))")
                }
                if let was = topSet(of: line.machine, in: previous), let now = topSet(of: line.machine, in: session) {
                    parts.append("top set \(was.label) -> \(now.label)")
                }
                let count = doc.sets.filter { $0.sessionId == previous.id && $0.exercise.machine == line.machine }.count
                if count != line.sets.count { parts.append("sets \(count) -> \(line.sets.count)") }
                then += parts.isEmpty ? " the same" : " " + parts.joined(separator: ", ")
                out.append(then)
            } else {
                out.append("  first time here")
            }
            for (index, set) in line.sets.enumerated() {
                var row = "  \(index + 1). \(set.label)"
                if let feel = set.feel { row += "  \(feel.rawValue)" }
                if index > 0, let rest = set.restS { row += ", after \(clockText(rest)) rest" }
                switch record(for: set) {
                case .weight(let previous)?:
                    row += "  PR: heaviest yet (was \(Shown.number(previous, machine: set.exercise.machine)))"
                case .reps(let previous)?:
                    row += "  PR: most reps at \(set.weightLabel) (was \(previous))"
                case nil:
                    break
                }
                out.append(row)
            }
        }
        return out.joined(separator: "\n")
    }

    // MARK: - Changing the day, mid day

    /// Exercises with at least one set in the open session, in the order done.
    ///
    /// THESE ARE HISTORY and the plan editor cannot touch them. A day is not a
    /// list of intentions once it has started - it is partly a record - so the
    /// editable part is only what has not happened yet.
    public var doneExercises: [Exercise] {
        guard let session = openSession else { return [] }
        var seen: [Exercise] = []
        for set in doc.sets.filter({ $0.sessionId == session.id }).sorted(by: { $0.seq < $1.seq })
        where !seen.contains(where: { $0.machine == set.exercise.machine }) {
            seen.append(set.exercise)
        }
        return seen
    }

    /// What is still to come: the session's plan, minus anything already done.
    public var remainingExercises: [Exercise] {
        guard let session = openSession, let plan = session.plan else { return [] }
        let done = Set(doneExercises.map(\.machine))
        return plan.filter { !done.contains($0.machine) }
    }

    /// Rewrite the REST of the day, mid session.
    ///
    /// He asked for this by describing the moment it is needed: halfway through,
    /// a machine is taken or something is not working, and the day has to change
    /// without ending. The idle screen decides the day, but a day survives
    /// contact with a busy gym only if it can be re-decided.
    ///
    /// ONE THING IS PROTECTED, and it is not a preference. What he has already
    /// lifted stays, in the order he lifted it, because that is a record rather
    /// than a plan.
    ///
    /// THE EXERCISE HE IS STANDING AT USED TO BE PROTECTED TOO, and it should
    /// not have been. The reason was real - `Plan.next` finds the next one by
    /// locating the current one, so dropping it stranded `skip to next` - but
    /// the rule was aimed at the symptom. An exercise with no sets on it has not
    /// happened yet, and walking up to a machine that is taken is the exact
    /// moment this screen exists for; refusing the swap made it useless for half
    /// of them.
    ///
    /// So the plan is taken as given and THE MACHINE IS MOVED to whatever now
    /// leads it. That is only safe from READY, which is why the editor will not
    /// offer the swap from the middle of a set: a running set, or one waiting on
    /// its reps, belongs to the exercise it started on, and repointing the
    /// machine under it would file the answer against the wrong name.
    ///
    /// An exercise with sets on it needs no rule at all. It is in
    /// `doneExercises`, so it is already at the front of `plan` here and the
    /// editor never offered it as something to remove.
    /// `wholeDay`: `remaining` is the WHOLE day in his order, done exercises
    /// included (the plan editor, 2026-10-11: "allow reordering past exercises
    /// too"). Then the order is kept as given, and only a done exercise missing
    /// from it is put back - a recorded set cannot leave the day.
    public func editPlan(_ remaining: [Exercise], noteSkips: Bool = true, wholeDay: Bool = false) {
        guard let index = doc.sessions.indices.last, doc.sessions[index].endTs == nil else { return }
        // NEVER WRITE A PLAN WITH NOTHING LEFT TO COME. `Plan.next`, `skip to
        // next` and the lead the session screen shows all read from this, and an
        // empty tail leaves every one of them with nowhere to go. The editor
        // refuses to switch the last one off; this is the same rule at the only
        // place that can enforce it.
        guard !remaining.isEmpty else { return }
        // Anything taken out of the day is a skip (#20). A taken machine says
        // so itself, with what replaced it, and asks for this to stay quiet.
        if noteSkips {
            let kept = Set(remaining.map(\.machine))
            for dropped in remainingExercises where !kept.contains(dropped.machine) {
                noteSkip(dropped.machine)
            }
        }
        var plan = wholeDay ? [] : doneExercises
        for exercise in remaining where !plan.contains(where: { $0.machine == exercise.machine }) {
            plan.append(exercise)
        }
        for exercise in doneExercises where !plan.contains(where: { $0.machine == exercise.machine }) {
            plan.append(exercise)
        }
        doc.sessions[index].plan = plan
        doc.sessions[index].updatedAt = Date()

        // THE MACHINE FOLLOWS THE LEAD, not just a removal.
        //
        // It used to move only when the current exercise was taken OUT of the
        // plan, which missed the commoner half of what this screen is for. He
        // said it: swap the current exercise for another one and going back
        // should offer to start the NEW one. Dragging something above the
        // current row is exactly that swap - both exercises are still in the
        // day, so nothing was removed, so nothing moved, and the session screen
        // came back still pointed at the old one while the list said otherwise.
        //
        // The rule is simply that the first row IS what comes next. That is
        // already true on the idle screen, where the lead is not picked but is
        // whatever sits at the top; this makes the plan editor say the same
        // thing rather than something subtly different.
        //
        // ONLY WHEN NOTHING HAS BEEN LIFTED ON IT, and this guard is load
        // bearing. An exercise he is part way through is in `doneExercises`, so
        // it is NOT in `remaining` at all - which means `remaining.first` is
        // some later exercise and a bare "is it the lead?" test would walk him
        // off a machine he is standing at mid-exercise. Sets on it mean he is
        // there; only an untouched exercise is a plan rather than a place.
        let lifted = doneExercises
        // In a whole-day list the lead is the first row NOT yet lifted on.
        let upNext = remaining.filter { exercise in
            !lifted.contains(where: { $0.machine == exercise.machine })
        }
        if case .ready(let config, let restSince) = state,
           !lifted.contains(where: { $0.machine == config.exercise.machine }),
           let lead = upNext.first,
           lead.machine != config.exercise.machine {
            // Loaded from the same place the idle screen loads it, so a
            // swapped-in exercise arrives at what he lifted last rather than at
            // zero.
            // The menu alone is the CONSTANT's weight, which is what this said
            // it avoided and did not (found with #18): it is only the unit and
            // the fallback now, and the weight is where he started it last.
            var known = Store.menu(for: doc.sessions[index].split,
                                   gym: doc.sessions[index].gym,
                                   from: doc)
                .first { $0.config.exercise.machine == lead.machine }?.config
            if let last = Store.lastStart(in: doc, gym: doc.sessions[index].gym)[lead.machine] {
                known = SetConfig(exercise: known?.exercise ?? lead, weight: last.0, unit: last.1)
            }
            // REST KEEPS RUNNING. He is still resting from the set he actually
            // did, and changing which machine he walks to next does not give him
            // that time back - restarting the clock would claim it did.
            state = .ready(known ?? SetConfig(exercise: lead, weight: 0, unit: .lb),
                           restSince: restSince)
        }
        save()
        syncSoon()
        mirror()
    }

    /// RECORD ONE EXERCISE THE DAY PLANNED AND DID NOT DO (GitHub #20).
    ///
    /// Bare: what, when, and where it sat in the plan; for a taken machine,
    /// what replaced it. Nothing for an exercise with sets on it today, and
    /// one row per exercise per kind, so ending the day after `next exercise`
    /// already noted a skip does not note it twice.
    func noteSkip(_ machine: String, replacedBy: String? = nil, at: Date = Date()) {
        guard let index = doc.sessions.indices.last, doc.sessions[index].endTs == nil else { return }
        let session = doc.sessions[index]
        guard !doc.sets.contains(where: { $0.sessionId == session.id && $0.exercise.machine == machine })
        else { return }
        var skips = session.skips ?? []
        guard !skips.contains(where: { $0.machine == machine && ($0.replacedBy == nil) == (replacedBy == nil) })
        else { return }
        let slot = session.plan?.firstIndex { $0.machine == machine } ?? -1
        skips.append(Skip(machine: machine, at: at, slot: slot, replacedBy: replacedBy))
        doc.sessions[index].skips = skips
        doc.sessions[index].updatedAt = Date()
    }

    /// Today's chosen order: what he built on the idle screen, frozen into the
    /// session at start. Falls back to the constant for sessions written before
    /// the idle screen existed.
    public var order: [SetConfig] {
        if let session = openSession {
            let all = Store.menu(for: session.split, gym: session.gym, from: doc).map(\.config)
            guard let chosen = session.plan else { return all }
            return chosen.compactMap { exercise in
                all.first { $0.exercise.machine == exercise.machine }
                    ?? SetConfig(exercise: exercise, weight: 0, unit: .lb)
            }
        }
        if case .idle(_, let plan) = state {
            return plan.filter(\.included).map(\.config)
        }
        return []
    }

    /// THE DAY AS THE SESSION STRIP SHOWS IT: the plan in order, then every
    /// other exercise for this split switched off behind it.
    ///
    /// The off ones are there so a last-minute addition is a tap on something
    /// already on screen rather than a trip to the plan editor. It is the same
    /// shape the idle screen's list has, which is the point - the strip is that
    /// list, mid-session, laid on its side.
    public var planStrip: [PlanItem] {
        guard let session = openSession else { return [] }
        var rows = order.map { PlanItem(config: $0, included: true) }
        for item in Store.menu(for: session.split, gym: session.gym, from: doc)
        where !rows.contains(where: {
            $0.config.exercise.machine == item.config.exercise.machine
        }) {
            rows.append(PlanItem(config: item.config, included: false))
        }
        return rows
    }

    // MARK: - Sync

    /// What the last sync did, for the one line the idle screen shows.
    /// What went wrong LAST TIME, or nil when there is nothing to say.
    ///
    /// SILENT ON SUCCESS, on purpose. This was a permanent status line on the
    /// idle screen reporting every outcome including the good ones, which put a
    /// sentence about plumbing on the screen where the next day gets decided. A
    /// sync that worked is not news; the app is local-first and a sync is
    /// allowed to fail, so the only outcome worth a pixel is the failure.
    /// The pending debounced sync, cancelled and replaced by the next one.
    private var queued: Task<Void, Never>?
    @Published public var syncTrouble: String?
    @Published public var syncing = false

    /// Push everything, adopt whatever comes back.
    ///
    /// NEVER BLOCKS ANYTHING. It is safe to call at any time and safe to fail:
    /// the server is LAN and VPN only, so at the gym this simply does not
    /// connect, and the document is left exactly as it was.
    ///
    /// A merge can only ADD records, so adopting the reply cannot lose a set he
    /// just did - even one logged seconds ago and not yet known to the server,
    /// because that set went up in the same request.
    public func sync() async {
        // THE RELEASE BUILD HAS NO SERVER. Not a failure to report - there is
        // simply nothing to sync to. See `Flavor`.
        guard !Flavor.release else { return }
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }

        let (merged, outcome) = await Sync.run(doc)
        switch outcome {
        case .merged(let sessions, let sets):
            if let merged {
                // The tombstones we just sent are now the server's problem, so
                // the phone stops carrying them. See `forgetDeleted`.
                // `pruneStraySets` runs on the way in too: sets have no
                // tombstone, so a stray the server still holds would otherwise
                // be handed back on every single sync.
                // A PRESET REPLACED UNDER THE LIST. If the idle list was a
                // preset and the merge brought down a different version of it
                // - he or a chat edited it elsewhere - the list stops matching
                // anything; load the default again so the screen shows the
                // version that won rather than a stale copy.
                let showedPreset = activePresetID
                doc = forgetDeleted(pruneStraySets(merged))
                rememberGlyphs()
                if showedPreset != nil, activePresetID == nil { adoptDefaultPreset() }
                save()
            }
            _ = (sessions, sets)
            syncTrouble = nil
        case .unreachable:
            // The expected failure, not an error: the server is LAN and VPN
            // only, so at the gym this is simply what happens.
            syncTrouble = "not synced   off the network"
        case .refused(let why):
            syncTrouble = "not synced   \(why)"
        }
    }

    /// Finished days, newest first. What the idle screen shows underneath the
    /// plan, so the last few sessions are visible while deciding the next one.
    public var recentDays: [Session] {
        liveSessions.filter { $0.endTs != nil }
            .sorted { $0.startTs > $1.startTs }
    }

    /// The idle screen's rows, in order, included flag and all.
    public var planRows: [PlanItem] {
        if case .idle(_, let plan) = state { return plan }
        return []
    }

    // MARK: - Session identity

    /// `YYYYMMDD` of the START, with a letter suffix if the date is taken.
    ///
    /// Start, not end: he trains near midnight and sessions cross it routinely,
    /// so a session must not change identity halfway through.
    public func mintSessionId(start: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.timeZone = .current
        let base = f.string(from: start)
        // RETIRED IDS COUNT. The phone forgets a removed day completely, so
        // without this the count comes back zero for a date already used and the
        // id gets handed out twice - which happened, and the second session
        // silently adopted the first one's sets from the server.
        let spent = (doc.retired ?? []).filter { $0.hasPrefix(base) }
        let taken = doc.sessions.filter { $0.id.hasPrefix(base) }.count + spent.count
        guard taken > 0 else { return base }
        // a, b, c... The first session on a date keeps the bare id, so ids
        // already written never change when a second session appears.
        let letter = String(UnicodeScalar(UInt8(97 + taken - 1)))
        return base + letter
    }

    /// Every session that has not been soft deleted. The base for everything
    /// derived, so a deleted day disappears from history, from the proposal and
    /// from the timeline in one place rather than five.
    public var liveSessions: [Session] {
        doc.sessions.filter { $0.deletedAt == nil }
    }

    public var openSession: Session? {
        liveSessions.last.flatMap { $0.endTs == nil ? $0 : nil }
    }

    // MARK: - Deleting a day

    /// Hide a day. Nothing is destroyed and it can be restored.
    public func deleteDay(_ id: String) {
        guard let index = doc.sessions.firstIndex(where: { $0.id == id }) else { return }
        doc.sessions[index].deletedAt = Date()
        doc.sessions[index].updatedAt = Date()
        // Its sets stay on disk. They are filtered out by session, so nothing
        // has to be found and removed - and nothing is lost if it comes back.
        if case .summary(let shown) = state, shown == id {
            state = Store.freshIdle(after: doc)
            adoptDefaultPreset()
        }
        save()
    }

    /// Throw the session in progress away as though it never happened.
    ///
    /// NOT `endSession`. That one keeps the day, freezes its summary and shows
    /// it; this is for a day that should leave no trace - started by mistake, or
    /// abandoned before it was a session at all.
    ///
    /// It marks rather than erases, and that is deliberate: the same tombstone
    /// the REMOVE control uses. A session started before the last sync is
    /// already on the server, and simply deleting the local copy would let the
    /// next merge hand it straight back. `forgetDeleted` drops it for good once
    /// the tombstone has travelled.
    public func discardSession() {
        if let index = doc.sessions.indices.last, doc.sessions[index].endTs == nil {
            let now = Date()
            doc.sessions[index].deletedAt = now
            doc.sessions[index].updatedAt = now
        }
        state = Store.freshIdle(after: doc)
        adoptDefaultPreset()
        save()
        mirror()
        // Get the tombstone up while the phone is probably still on the network
        // it was on. Failing is fine - the day is hidden either way.
        Task { await self.sync() }
    }

    /// Sets that cannot belong to the session they claim.
    ///
    /// A SET HAPPENED DURING ITS SESSION. That is not a preference, it is what a
    /// session is, so a set stamped outside its own day's start and end is
    /// wreckage rather than data. Only FINISHED days are judged - a session
    /// still open has no end to be outside of.
    ///
    /// This exists because a re-minted id let 23 test sets attach themselves to
    /// the 2026-09-08 leg day, and cleaning the server could not fix it: sets
    /// are a pure union with no tombstone, so the phone simply pushed them back
    /// up. The phone has to be the one to let go.
    ///
    /// Applied at load AND to every merged reply, for that same reason - drop
    /// them locally only, and the next sync hands them straight back.
    private func pruneStraySets(_ document: Document) -> Document {
        var out = document
        var window: [String: (Date, Date)] = [:]
        for session in out.sessions {
            if let end = session.endTs { window[session.id] = (session.startTs, end) }
        }
        out.sets.removeAll { set in
            guard let (start, end) = window[set.sessionId] else {
                // No session at all: unreachable by every screen in the app.
                return !out.sessions.contains { $0.id == set.sessionId }
            }
            return set.at < start || set.at > end
        }
        return out
    }

    /// Everything the phone no longer has any use for, dropped.
    ///
    /// REMOVING A DAY IS FINAL ON THE PHONE (owner, 2026-09-08). There is no
    /// bring-back, and the app does not carry removed days around: the session
    /// and all of its sets leave the local document.
    ///
    /// ONLY EVER CALLED ON A MERGED REPLY, and that ordering is the whole point.
    /// The delete is held locally as a tombstone until a sync succeeds, and that
    /// sync is what carries it to the server - so by the time this drops it, the
    /// server has already been told. Forget first and the server would hand the
    /// day straight back as live on the next sync.
    ///
    /// THE SERVER STILL KEEPS IT. This is the phone declining to fetch its own
    /// deletions back, not a purge. the server holds the durable record, and that is
    /// where a day would have to come from if one ever mattered again.
    private func forgetDeleted(_ document: Document) -> Document {
        var out = document
        let dead = Set(out.sessions.filter { $0.deletedAt != nil }.map(\.id))
        guard !dead.isEmpty else { return out }
        out.sessions.removeAll { dead.contains($0.id) }
        out.sets.removeAll { dead.contains($0.sessionId) }
        // Remember that the id was spent, even though the day itself is gone.
        // `mintSessionId` reads this, and without it the id comes back around.
        var retired = Set(out.retired ?? [])
        retired.formUnion(dead)
        out.retired = retired.sorted()
        return out
    }

    /// A finished day broken into one line per exercise, in the order he did
    /// them, each carrying every set it took.
    ///
    /// DERIVED FROM THE SETS, not from `session.summary`. The frozen summary is
    /// deliberately only the best set of each exercise - it answers "what did
    /// that day amount to", which is the right question the moment a day ends.
    /// The recent screen asks a different one, "what exactly did I do", and only
    /// the sets can answer it. Both readings of the same day are legitimate and
    /// this is why they come from different places.
    public func breakdown(of session: Session) -> [DayLine] {
        let sets = doc.sets
            .filter { $0.sessionId == session.id }
            .sorted { $0.seq < $1.seq }

        var order: [String] = []
        var grouped: [String: [LiftSet]] = [:]
        for set in sets {
            let machine = set.exercise.machine
            if grouped[machine] == nil { order.append(machine) }
            grouped[machine, default: []].append(set)
        }
        return order.map { DayLine(machine: $0, sets: grouped[$0] ?? []) }
    }

    /// Deleted days, newest first. Shown so they can be brought back.
    public var deletedDays: [Session] {
        doc.sessions.filter { $0.deletedAt != nil }
            .sorted { $0.startTs > $1.startTs }
    }

    public func endSession() {
        guard let index = doc.sessions.indices.last, doc.sessions[index].endTs == nil else {
            state = Store.freshIdle(after: doc)
            adoptDefaultPreset()
            save()
            return
        }
        let ended = Date()
        // Whatever was planned and never started is a skip, at the end. And a
        // skip noted earlier that undo has since walked back into a set is no
        // longer one: only a TAKEN row survives sets on its exercise, because
        // the machine really was taken even if he got to it later.
        for left in remainingExercises { noteSkip(left.machine, at: ended) }
        let id = doc.sessions[index].id
        let lifted = Set(doc.sets.filter { $0.sessionId == id }.map(\.exercise.machine))
        doc.sessions[index].skips = doc.sessions[index].skips?
            .filter { $0.replacedBy != nil || !lifted.contains($0.machine) }
        doc.sessions[index].endTs = ended
        doc.sessions[index].summary = buildSummary(for: doc.sessions[index], ended: ended)
        doc.sessions[index].updatedAt = ended
        state = .summary(doc.sessions[index].id)
        save()
        // The day is over; so is the lock screen surface.
        mirror()
        // THE OTHER MOMENT WORTH SYNCING. The day is closed and its summary is
        // frozen, so this is the most complete the document will ever be until
        // the next set. Detached and unawaited: ending a day must not wait on a
        // network that is usually not there.
        Task { await self.sync() }
    }

    /// Freeze what the day came to.
    private func buildSummary(for session: Session, ended: Date) -> SessionSummary {
        let sets = doc.sets.filter { $0.sessionId == session.id }
        // Order of first appearance, so the summary reads in the order he did it.
        var seen: [String] = []
        for set in sets.sorted(by: { $0.seq < $1.seq })
        where !seen.contains(set.exercise.machine) {
            seen.append(set.exercise.machine)
        }
        let best: [String] = seen.map { machine in
            let here = sets.filter { $0.exercise.machine == machine }
            // Heaviest, and most reps at that weight - the set worth reading back.
            let top = here.max { a, b in
                a.weight == b.weight ? a.reps < b.reps : a.weight < b.weight
            }
            guard let top else { return machine }
            return "\(machine)   \(top.label)"
        }
        return SessionSummary(
            sets: sets.count, exercises: seen.count,
            minutes: max(0, Int(ended.timeIntervalSince(session.startTs) / 60)),
            best: best)
    }

    /// The finished session behind a `.summary` state.
    public var summarised: Session? {
        guard case .summary(let id) = state else { return nil }
        return doc.sessions.first { $0.id == id }
    }

    // MARK: - Sets

    /// The last set of the open session, which is what everything carries
    /// forward from.
    public var lastSet: LiftSet? {
        guard let session = openSession else { return doc.sets.max(by: { $0.at < $1.at }) }
        return doc.sets.filter { $0.sessionId == session.id }.max(by: { $0.seq < $1.seq })
    }

    // MARK: - The one writer

    /// Apply a transition. THE ONLY WAY STATE CHANGES.
    ///
    /// IT USED TO SNAPSHOT ITSELF FIRST. Every call pushed the previous state
    /// onto an undo stack, which made `back` possible without any transition
    /// knowing how to reverse itself - written against his own note that he will
    /// mistap reps, and a machine with no undo stops getting used.
    ///
    /// Correcting a set answered that note better, and the stack came out with
    /// the button. See `menu` in `ContentView` for why keeping both was worse
    /// than keeping either.
    public func apply(_ t: Move) {
        // A PRESET BEING EDITED IN PLACE: the one the list matched before a
        // toggle or a drag becomes whatever the list is after it. See
        // `Presets.swift`.
        let editingPreset: String? = {
            switch t {
            case .toggleExercise, .moveExercise: return activeSlotID
            default: return nil
            }
        }()
        switch (t, state) {
        case (.startSession, .idle(let split, let plan)):
            let chosen = plan.filter(\.included)
            // At least one. The idle screen refuses to leave nothing, so this
            // is belt to that braces rather than a real branch.
            guard let lead = chosen.first else { return }
            let now = Date()
            doc.sessions.append(Session(
                id: mintSessionId(start: now), split: split, lead: nil,
                gym: lead.config.exercise.gym,
                plan: chosen.map(\.config.exercise),
                startTs: now, endTs: nil, bodyweight: bodyweight))
            state = .ready(lead.config, restSince: nil)

        case (.pickSplit(let split), .idle):
            state = .idle(split, plan: Store.proposal(for: split, gym: lastGym, from: doc))
            adoptDefaultPreset()

        case (.toggleExercise(let index), .idle(let split, var plan)):
            guard plan.indices.contains(index) else { return }
            // Never let the last one be switched off: a day with no exercises
            // is not a day, and `start` would have nothing to lead with.
            if plan[index].included, plan.filter(\.included).count == 1 { return }
            plan[index].included.toggle()
            state = .idle(split, plan: Store.settle(plan))

        case (.moveExercise(let from, let to), .idle(let split, var plan)):
            plan.move(fromOffsets: from, toOffset: to)
            state = .idle(split, plan: Store.settle(plan))

        case (.edit(let config), .ready(_, let since)):
            state = .ready(config, restSince: since)

        case (.pickExercise(let config), .ready(_, let since)):
            // Change exercise at any time. The plan is a recommendation, and the
            // timeline is how he overrides it.
            state = .ready(config, restSince: since)

        case (.startSet, .ready(let c, _)):
            // The LEAD is whatever actually went first, not what was proposed.
            if let index = doc.sessions.indices.last, doc.sessions[index].lead == nil {
                doc.sessions[index].lead = c.exercise
            doc.sessions[index].updatedAt = Date()
            }
            state = .lifting(c, startedAt: Date())

        case (.endSet, .lifting(let c, let startedAt)):
            // Rest starts HERE, at the end of the set, and runs through the
            // questions. He is already resting while he taps.
            state = .count(c, startedAt: startedAt, endedAt: Date())

        case (.reps(let n), .count(let c, let startedAt, let endedAt)):
            state = .feel(c, reps: max(0, n),
                          durationS: Int(endedAt.timeIntervalSince(startedAt)),
                          endedAt: endedAt)

        case (.feel(let f), .feel(let c, let reps, let durationS, let endedAt)):
            // The set is recorded HERE and nowhere else, which is why undo can
            // be a simple truncate back to a set count.
            record(config: c, reps: reps, feel: f, durationS: durationS, endedAt: endedAt)
            state = .ready(c, restSince: endedAt)

        case (.endExercise, _):
            guard let current = state.config, let session = openSession else { break }
            // Moving on from an exercise with no sets on it is a skip.
            noteSkip(current.exercise.machine)
            _ = session
            if let following = Plan.next(after: current.exercise, in: order) {
                state = .ready(following, restSince: state.restSince)
            } else {
                endSession()
                return
            }

        case (.endSession, _):
            endSession()
            return

        case (.finish, .summary):
            state = Store.freshIdle(after: doc)
            adoptDefaultPreset()

        default:
            // A move that does not apply to this state. Nothing happens.
            return
        }

        if let editingPreset { rewritePreset(editingPreset) }
        save()
        mirror()
    }

    /// MIRROR THE MACHINE ONTO THE LOCK SCREEN.
    ///
    /// Called from every place the machine moves - the one writer, undo, and
    /// the two ways a day can finish - rather than from a `didSet`, so it is
    /// visible at each call site that the surface is being kept in step.
    ///
    /// COUNT AND FEEL ARE RESTING. They are two questions asked of him while
    /// the same rest runs, the lock screen cannot answer either, and a surface
    /// that changed three times during one rest would be reporting his tapping
    /// rather than his training.
    public func mirror() {
        guard #available(iOS 26.0, *) else { return }
        let done = openSession.map { session in
            doc.sets.filter { $0.sessionId == session.id }.count
        } ?? 0

        // What comes after this rest: the exercise, the weight on the stepper
        // and the rep count the grid would highlight.
        func upcoming(_ config: SetConfig) -> String {
            "\(config.exercise.machine) \(config.lineLabel)x\(repHint)"
        }
        let content: TallyAttributes.ContentState?
        switch state {
        case .idle, .summary:
            Store.buzz(at: nil)
            content = nil
        case .ready(let config, let since):
            let ready = since == nil ? nil : readyAt(config)
            content = .init(phase: .resting, restSince: since,
                            exercise: config.exercise.machine, setsDone: done,
                            next: upcoming(config),
                            restTarget: restTarget(for: config.exercise.machine),
                            readyAt: ready, targetReps: since == nil ? nil : targetReps(config))
            Store.buzz(at: ready)
        case .lifting(let config, let startedAt):
            Store.buzz(at: nil)
            content = .init(phase: .lifting, setStartedAt: startedAt,
                            exercise: config.exercise.machine, setsDone: done)
        case .count(let config, _, let endedAt):
            content = .init(phase: .resting, restSince: endedAt,
                            exercise: config.exercise.machine, setsDone: done,
                            next: upcoming(config),
                            restTarget: restTarget(for: config.exercise.machine))
        case .feel(let config, _, _, let endedAt):
            content = .init(phase: .resting, restSince: endedAt,
                            exercise: config.exercise.machine, setsDone: done,
                            next: upcoming(config),
                            restTarget: restTarget(for: config.exercise.machine))
        }

        guard let content else {
            Task { if #available(iOS 26.0, *) { await Live.end() } }
            return
        }
        if Live.current == nil {
            guard let session = openSession else { return }
            Live.start(TallyAttributes(sessionId: session.id,
                                       split: session.split.rawValue), content)
        } else {
            Task { if #available(iOS 26.0, *) { await Live.update(content) } }
        }
    }

    // MARK: - Recording

    private func record(config: SetConfig, reps: Int, feel: Feel, durationS: Int, endedAt: Date) {
        guard let session = openSession else { return }
        let seq = doc.sets.filter { $0.sessionId == session.id }.count + 1
        // `at` IS WHEN THE SET ENDED, not when the questions were answered.
        //
        // It used to be `Date()`, taken at the moment `feel` landed, which made
        // it drift by however long he took to tap two buttons - and made it a
        // useless origin for rest, because rest starts when the set ENDS and
        // runs through the questions. Everything downstream measures from here.
        doc.sets.append(LiftSet(
            id: UUID(), sessionId: session.id, seq: seq,
            exercise: config.exercise, weight: config.weight, unit: config.unit,
            reps: reps, partials: 0,
            restS: rest(before: endedAt.addingTimeInterval(-Double(durationS))),
            durationS: durationS, feel: feel, note: nil, at: endedAt,
            edited: nil, updatedAt: nil))
        // DID IT BEAT ANYTHING? Against every earlier set of this exercise in a
        // live session, which is the history the rest of the app believes.
        if let set = doc.sets.last {
            let live = Set(liveSessions.map(\.id))
            let history = doc.sets.filter { live.contains($0.sessionId) }
            switch Progress.record(set, against: history) {
            case .reps(let previous)?:
                recordFlash = RecordFlash(id: set.id,
                    text: "PR  \(set.label), best at \(set.weightLabel) was \(previous)")
            case .weight(let previous)?:
                recordFlash = RecordFlash(id: set.id,
                    text: "PR  heaviest yet, \(set.label), was \(Shown.number(previous, machine: set.exercise.machine))")
            case nil:
                break
            }
        }
        // EVERY SET, NOT EVERY DAY. See `syncSoon`.
        syncSoon()
    }

    // MARK: - Exercises he added himself

    /// ADD AN EXERCISE THE CONSTANT NEVER HEARD OF.
    ///
    /// The constant is everything he had a number for on 2026-09-08, and a gym
    /// is not a fixed list: the reverse pec dec turned up on Sep 13 and had to
    /// be written into the ctx inbox as prose, because the app had no row for
    /// it. One added here behaves exactly like a constant one - off by default,
    /// dragged in when he wants it, carrying its weight forward after the first
    /// time.
    ///
    /// NAME IS IDENTITY, lowercased, because that is what a set record keys on:
    /// `Exercise` is `(machine, gym)` and always has been. Adding a name that
    /// already exists is an EDIT of that row rather than a second one, which is
    /// also what makes two phones adding "reverse pec dec" agree.
    @discardableResult
    public func addExercise(_ machine: String, split: Split, weight: Double,
                            unit: Unit, symbol: String, art: String? = nil) -> Bool {
        let name = machine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        // The constant owns its own names. Letting one be shadowed would make
        // two rows that mean the same machine and log to the same key.
        let taken = Split.allCases.flatMap { Plan.exercises(for: $0, gym: lastGym) }
        guard !taken.contains(where: { $0.exercise.machine.lowercased() == name.lowercased() })
        else { return false }

        var catalog = doc.catalog ?? []
        let entry = CustomExercise(machine: name, split: split, weight: weight,
                                   unit: unit, glyph: symbol, art: art)
        if let index = catalog.firstIndex(where: { $0.id == entry.id }) {
            catalog[index].machine = name
            catalog[index].split = split
            catalog[index].weight = weight
            catalog[index].unit = unit
            catalog[index].glyph = symbol
            catalog[index].art = art
            catalog[index].deletedAt = nil
            catalog[index].updatedAt = Date()
        } else {
            catalog.append(entry)
        }
        doc.catalog = catalog
        rememberGlyphs()
        // The idle screen is showing a proposal built before this existed.
        if case .idle(let split, _) = state, openSession == nil {
            state = .idle(split, plan: Store.proposal(for: split, gym: lastGym, from: doc))
        }
        save()
        syncSoon()
        return true
    }

    /// Stop OFFERING one. The sets that already reference it are untouched: it
    /// stops being available, it does not stop having happened.
    public func removeExercise(_ machine: String) {
        guard var catalog = doc.catalog,
              let index = catalog.firstIndex(where: { $0.id == machine.lowercased() })
        else { return }
        catalog[index].deletedAt = Date()
        catalog[index].updatedAt = Date()
        doc.catalog = catalog
        rememberGlyphs()
        if case .idle(let split, _) = state, openSession == nil {
            state = .idle(split, plan: Store.proposal(for: split, gym: lastGym, from: doc))
        }
        save()
        syncSoon()
    }

    /// Hand the drawn-icon lookup the glyphs he picked.
    ///
    /// A REGISTRY RATHER THAN A PARAMETER, because five screens draw an icon
    /// from a machine NAME and none of them otherwise needs to know that a
    /// catalog exists. It is written here, on every load and every change, so
    /// there is exactly one writer.
    func rememberGlyphs() {
        var chosen: [String: String] = [:]
        var art: [String: String] = [:]
        for added in doc.catalog ?? [] where added.deletedAt == nil {
            chosen[added.id] = added.glyph
            if let picked = added.art { art[added.id] = picked }
        }
        Icons.chosen = chosen
        Icons.chosenArt = art
    }

    /// BONUS WORK, ADDED TO A DAY THAT IS ALREADY CLOSED.
    ///
    /// His own words, 2026-09-13: "the card read 15 sets but the night was 17,
    /// semi-sup and pec dec both happened post-end. Bonus work at the end is
    /// normal for him, not an edge case." The app had no way to say so, and the
    /// two sets went into the ctx inbox as prose instead - which is the thing
    /// the app exists to stop.
    ///
    /// THE DAY IS EXTENDED, NOT FAKED. A set stamped after `endTs` is exactly
    /// what `pruneStraySets` exists to delete, and it would be right to: a set
    /// outside its session's window is a set that belongs to no day. So ending
    /// the day is treated as what it actually was - the end of the part he was
    /// logging - and the session's end moves out to cover the work that really
    /// happened after it. The summary is rebuilt, because a frozen summary that
    /// disagrees with the sets under it is worse than no summary.
    ///
    /// IT IS MARKED. There is no rest before it and no time under load, because
    /// nothing measured either; it is typed, like a correction, and it says so
    /// the same way. `added` is the field name, so the row can carry one mark
    /// meaning THE WHOLE ROW was typed rather than measured.
    public func addSet(to sessionId: String, exercise: Exercise, weight: Double,
                       unit: Unit, reps: Int, feel: Feel?) {
        guard let index = doc.sessions.firstIndex(where: { $0.id == sessionId }),
              doc.sessions[index].deletedAt == nil else { return }
        let now = Date()
        let seq = (doc.sets.filter { $0.sessionId == sessionId }.map(\.seq).max() ?? 0) + 1
        doc.sets.append(LiftSet(
            id: UUID(), sessionId: sessionId, seq: seq,
            exercise: exercise, weight: weight, unit: unit, reps: reps, partials: 0,
            restS: nil, durationS: nil, feel: feel, note: nil, at: now,
            edited: ["added"], updatedAt: now))

        if let end = doc.sessions[index].endTs, end < now {
            doc.sessions[index].endTs = now
            doc.sessions[index].summary = buildSummary(for: doc.sessions[index], ended: now)
        }
        doc.sessions[index].updatedAt = now
        save()
        syncSoon()
    }

    /// GO BACK AND FIX A SET, AND SAY THAT YOU DID.
    ///
    /// He asked for this in the plainest way there is: he mistypes reps, or
    /// picks the wrong feel, or the weight on the machine was not the weight he
    /// had set, and noticing two sets later should not mean living with it.
    ///
    /// EVERY CHANGE IS RECORDED AS A CHANGE. The stack is append-only because a
    /// log that rewrites itself cannot be trusted, and an edit that left no mark
    /// would be exactly that rewrite. So the field names go on the set and the
    /// screen draws a star beside them: the reading and how much to trust the
    /// reading are two facts, and both are kept.
    ///
    /// WHAT CANNOT BE EDITED is everything the machine measured rather than he
    /// typed - the rest, the time under load, when it ended. Those are the
    /// facts this app exists to collect for free, and a hand-corrected one is
    /// worth less than a gap.
    public func editSet(_ id: UUID, weight: Double? = nil, reps: Int? = nil,
                        feel: Feel? = nil) {
        guard let index = doc.sets.firstIndex(where: { $0.id == id }) else { return }
        var set = doc.sets[index]
        var marked = Set(set.edited ?? [])
        var changed = false

        // EDIT SYNC (GitHub #12). Correcting the weight of the LATEST set of
        // the exercise he is on also moves the weight for the next set - he
        // fixed a number he is about to lift again. Unless he already moved the
        // stepper since that set: then the stepper is the newer intention, and
        // a correction to the past must not overwrite it. "Moved since" is read
        // as "no longer equal to what the set said", which needs no marker.
        if let weight, weight != set.weight,
           case .ready(var config, let since) = state,
           config.exercise == set.exercise, config.weight == set.weight,
           let session = openSession, set.sessionId == session.id,
           doc.sets.filter({ $0.sessionId == session.id && $0.exercise == set.exercise })
               .max(by: { $0.seq < $1.seq })?.id == set.id {
            config.weight = weight
            state = .ready(config, restSince: since)
            weightFlash = Date()
            mirror()
        }

        if let weight, weight != set.weight {
            set.weight = weight
            marked.insert("weight")
            changed = true
        }
        if let reps, reps != set.reps {
            set.reps = reps
            marked.insert("reps")
            changed = true
        }
        if let feel, feel != set.feel {
            set.feel = feel
            marked.insert("feel")
            changed = true
        }
        // A press that lands on the value already there is not an edit, and
        // must not put a star on a set that is telling the truth.
        guard changed else { return }

        set.edited = marked.sorted()
        set.updatedAt = Date()
        doc.sets[index] = set
        save()
        syncSoon()
    }

    /// SYNC SHORTLY, AND ONLY ONCE.
    ///
    /// the server used to hear from the phone twice a day - at app open and when a day
    /// ended - which is fine for a backup and useless for anything reading the
    /// log while he is training. Mid-session is exactly when the server is at
    /// its most stale, and mid-session is when a question about the day is
    /// worth asking.
    ///
    /// DEBOUNCED, because the moments worth sending cluster: a set lands, its
    /// feel lands a second later, he corrects a number after that. One send a
    /// couple of seconds behind the last of them is the same information for a
    /// third of the requests.
    ///
    /// It costs nothing when it fails. The server is LAN and VPN only, the app
    /// is local first, and a failed sync already means precisely nothing.
    public func syncSoon(after seconds: Double = 2) {
        queued?.cancel()
        queued = Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return }
            await self?.sync()
        }
    }

    /// Seconds of rest before a set that started at `startedAt`.
    ///
    /// FROM THE PREVIOUS SET'S END TO THIS SET'S START, which is the only
    /// definition that matches what the screen shows him. The live row counts up
    /// from the previous set's end and freezes when he presses start, so the
    /// number recorded here is exactly the number he watched stop.
    ///
    /// It used to be "now minus the previous set's `at`", measured when `feel`
    /// landed against a timestamp that was itself a `feel` moment. That counted
    /// the questions at one end and not the other, so the stored value was
    /// several seconds short of the one on screen and the row visibly jumped
    /// down the instant a set began.
    private func rest(before startedAt: Date) -> Int? {
        guard let previous = lastSet else { return nil }
        return max(0, Int(startedAt.timeIntervalSince(previous.at)))
    }

    /// Sets done in the current session, for the header.
    public var setsThisSession: Int {
        guard let session = openSession else { return 0 }
        return doc.sets.filter { $0.sessionId == session.id }.count
    }

    /// Sets done of the CURRENT exercise. What "set 3" in the header means.
    public var setsThisExercise: Int {
        guard let session = openSession, let config = state.config else { return 0 }
        return doc.sets.filter {
            $0.sessionId == session.id && $0.exercise == config.exercise
        }.count
    }

    /// The transitions available right now. The buttons render this list, so the
    /// screen cannot offer something the machine would refuse.
    public var available: [Move] {
        switch state {
        case .idle:
            return [.startSession]
        case .ready:
            return [.startSet, .endExercise]
        case .lifting:
            return [.endSet]
        case .count, .feel:
            return []          // the grid and the feel row supply these
        case .summary:
            return [.finish]
        }
    }

    /// The exercise before the current one in the plan, for the context strip.
    public var previousExercise: String? {
        guard let config = state.config else { return nil }
        return Plan.previous(before: config.exercise, in: order)?.exercise.machine
    }

    /// The exercise after the current one. `skip to next` goes here.
    public var upcomingExercise: String? {
        guard let config = state.config else { return nil }
        return Plan.next(after: config.exercise, in: order)?.exercise.machine
    }

    /// EVERY set of the current exercise this session, oldest first.
    ///
    /// The whole list rather than just the last one: what he wants between sets
    /// is the shape of the exercise so far, not one line of it.
    public var setsHere: [LiftSet] {
        guard let session = openSession, let config = state.config else { return [] }
        return doc.sets
            .filter { $0.sessionId == session.id && $0.exercise == config.exercise }
            .sorted { $0.seq < $1.seq }
    }

    /// What to highlight on the rep grid: whatever he did last time on this
    /// exercise. There is no target any more, and "same as last set" is the
    /// better default anyway - it is a fact rather than an intention.
    public var repHint: Int {
        setsHere.last?.reps
            ?? doc.sets.filter { $0.exercise == state.config?.exercise }
                .max(by: { $0.at < $1.at })?.reps
            ?? 8
    }

    /// Every exercise in today's plan, for the tappable timeline.
    public var timeline: [SetConfig] { order }

    /// The split in play: the one idle is proposing, or the open session's.
    ///
    /// IDLE WINS, and the order here is the bug. It used to ask `openSession`
    /// first, so a session left open in the document - one the machine is no
    /// longer in, such as an orphan from an undone start - overrode the split
    /// idle was actually showing. Tapping a day button changed the state and the
    /// screen did not move: the highlight, the proposal and the days-since line
    /// all kept answering for the stale session.
    ///
    /// Being in `.idle` MEANS no session is being executed, so when the machine
    /// says idle, the idle split is the answer and nothing in the document gets
    /// to contradict it.
    public var currentSplit: Split {
        if case .idle(let split, _) = state { return split }
        if let session = openSession { return session.split }
        return .push
    }

    /// Next split in the continuum: whatever did not happen most recently.
    public var nextSplit: Split { currentSplit }

    /// Where the next session will be. See `Store+Gym.swift`.
    public var lastGym: String { Store.currentGym(in: doc) }

    /// The last FINISHED, LIVE day of the split being proposed.
    ///
    /// The day the idle screen is really talking about: "last legs" when legs is
    /// selected, not the last day of any kind. Finished and live, which is the
    /// same filter the rest of the app uses - a removed day is not a previous
    /// day, and a session open right now is not its own predecessor.
    public var lastSameSplit: Session? {
        liveSessions
            .filter { $0.split == nextSplit && $0.endTs != nil }
            .max { $0.startTs < $1.startTs }
    }

    /// How long ago that day was, in CALENDAR days by the date it started.
    ///
    /// It was whole 24-hour periods, so last night's 23:00 push read `today`
    /// at 17:00 the next day (his report, 2026-10-07). Midnight is the line:
    /// a day that started before it is `yesterday`.
    public var daysSinceSameSplit: Int? {
        guard let previous = lastSameSplit else { return nil }
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: previous.startTs),
                                       to: calendar.startOfDay(for: Date())).day
    }
}
