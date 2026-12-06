import Foundation

/// TWO PRESET DAYS PER SPLIT, A AND B, worked out from what he actually does.
///
/// His ask, 2026-10-06: buttons for "Push A / Push B, with preset exercises
/// there", "sensible A/B splits based on my recent activity", and "default be
/// the other split since last session".
///
/// THEY ARE `SavedPlan`s, ids `push-a`, `push-b` and so on, in the document. So
/// they sync and back up like everything else, and the MCP's `save_plan(split,
/// "A", ...)` writes the very same record - a chat can rewrite Push B and the
/// idle screen shows it.
///
/// NOT THE LAST TWO SESSIONS. That was the obvious rule and the log shows why it
/// fails: a squat-only legs day and a three-exercise pull day are real days, and
/// a preset copied from either is a preset he would never pick. So:
///
/// 1. The pool is the last six FULL sessions of the split - four exercises or
///    more. A short day says what happened, not what a day is.
/// 2. The core is every exercise in at least half of them, in its usual order.
/// 3. A and B differ by LEAD, the program's organising idea: push rotates
///    incline, dips, flat; pull rotates wide grip and row. Legs never rotates -
///    squat first, RDL second, both days.
/// 4. Exercises he ALTERNATES rather than pairs are split between the two: two
///    stand-ins for each other that were in the same session less than half the
///    times either appeared. Seated and lying leg curl, in his log. Overhead
///    extension and pushdowns are stand-ins too, but he does both every push
///    day, so they stay together.
public enum Presets {
    /// What leads, in rotation order. Legs has none: squat never rotates.
    static let leads: [Split: [String]] = [
        .push: ["incline barbell", "dips", "flat barbell bench"],
        .pull: ["wide grip pull ups", "barbell row"],
        .legs: [],
    ]

    /// Legs' fixed head, from the program: squat first, RDL second.
    static let legsHead = ["squat", "RDL"]

    static let poolSize = 6
    static let fullDay = 4

    /// A and B for one split. `sessions` is each past session's exercises in
    /// the order he did them, OLDEST FIRST. `menu` is every exercise the split
    /// offers, which bounds what a preset may contain and orders the fallback.
    public static func generate(split: Split, sessions: [[String]], menu: [String],
                                fallback: [String]) -> (a: [String], b: [String]) {
        let offered = Set(menu)
        let pool = sessions.map { $0.filter(offered.contains) }
            .filter { $0.count >= fullDay }
            .suffix(poolSize)

        var core: [String]
        if pool.isEmpty {
            core = fallback.filter(offered.contains)
        } else {
            var seen: [String: Int] = [:]
            var position: [String: Double] = [:]
            for day in pool {
                for (index, name) in day.enumerated() {
                    seen[name, default: 0] += 1
                    // Relative position, so a long day and a short one weigh
                    // the same on where an exercise usually sits.
                    position[name, default: 0] += Double(index) / Double(max(1, day.count - 1))
                }
            }
            let needed = (pool.count + 1) / 2
            core = seen.filter { $0.value >= needed }.keys
                .sorted { position[$0]! / Double(seen[$0]!) < position[$1]! / Double(seen[$1]!) }
        }

        // 4. Split what he alternates.
        var onlyA: Set<String> = []
        var onlyB: Set<String> = []
        let days = pool.map(Set.init)
        for (i, x) in core.enumerated() {
            for y in core[(i + 1)...] where Anatomy.alternates(x).contains(y)
                && Anatomy.alternates(y).contains(x)
                && !onlyA.contains(x) && !onlyB.contains(x) {
                let either = days.filter { $0.contains(x) || $0.contains(y) }.count
                let both = days.filter { $0.contains(x) && $0.contains(y) }.count
                if either > 0, Double(both) < Double(either) / 2 {
                    onlyA.insert(x)
                    onlyB.insert(y)
                }
            }
        }

        func lead(_ day: [String], with first: String?) -> [String] {
            guard let first else { return day }
            return [first] + day.filter { $0 != first }
        }

        var a = core.filter { !onlyB.contains($0) }
        var b = core.filter { !onlyA.contains($0) }

        if split == .legs {
            let head = legsHead.filter(offered.contains)
            a = head + a.filter { !head.contains($0) }
            b = head + b.filter { !head.contains($0) }
        } else {
            // 3. A takes the rotation lead he uses most; B the next one round.
            let rotation = (leads[split] ?? []).filter(offered.contains)
            let firstA = rotation.first { a.first == $0 } ?? rotation.first { a.contains($0) }
                ?? rotation.first
            let nextIndex = firstA.flatMap { rotation.firstIndex(of: $0) }.map { ($0 + 1) % max(1, rotation.count) }
            let firstB = nextIndex.map { rotation[$0] }
            a = lead(a, with: firstA)
            b = lead(b, with: firstB)
        }
        if b == a, b.count > 2 {
            // Nothing to tell them apart: rotate the first accessory forward so
            // B is at least a different day to look at.
            b.swapAt(1, 2)
        }
        return (a, b)
    }

    /// How alike a preset and a day are: the same lead counts double, then
    /// the share of exercises in common.
    public static func likeness(_ preset: [String], _ day: [String]) -> Double {
        guard !preset.isEmpty, !day.isEmpty else { return 0 }
        let shared = Set(preset).intersection(day).count
        let union = Set(preset).union(day).count
        return (preset.first == day.first ? 2 : 0) + Double(shared) / Double(max(1, union))
    }
}

extension Store {
    /// The two preset ids for a split: `push-a`, `push-b`. The same ids the
    /// MCP's `save_plan(split, "A" | "B", ...)` produces.
    public static func presetIDs(_ split: Split) -> [String] {
        ["\(split.rawValue)-a", "\(split.rawValue)-b"]
    }

    /// The stored presets for a split, A then B.
    public func presets(for split: Split) -> [SavedPlan] {
        Store.presetIDs(split).compactMap { id in
            (doc.plans ?? []).first { $0.id == id && $0.deletedAt == nil }
        }
    }

    /// THE THIRD SLOT: whatever the day is when it is neither A nor B.
    ///
    /// His ask, 2026-10-07: a `custom` button beside A and B, "if its not a or
    /// b then we edit custom". It is where a day pushed from a chat lands - the
    /// MCP's `tally_push_day` writes `push-custom` and pushes it - and where a
    /// time fit or a toggle off a non-preset list is kept, so a day
    /// he built by hand is one tap away instead of gone the moment he looks at
    /// A. Never generated: it exists once he or a chat has made one.
    public static func customID(_ split: Split) -> String { "\(split.rawValue)-custom" }

    public func customPlan(for split: Split) -> SavedPlan? {
        (doc.plans ?? []).first { $0.id == Store.customID(split) && $0.deletedAt == nil }
    }

    /// A, B and custom, the three the idle row can load.
    func slots(for split: Split) -> [SavedPlan] {
        presets(for: split) + [customPlan(for: split)].compactMap { $0 }
    }

    /// WHICH SLOT AN EDIT GOES TO: the preset the list is showing, and custom
    /// whenever it is showing neither A nor B.
    public var activeSlotID: String? {
        guard case .idle(let split, _) = state else { return nil }
        return activePresetID ?? Store.customID(split)
    }

    /// Keep the list as custom, creating it the first time. Only when the list
    /// is not A or B - an edit on A is A's - unless custom is the pill he
    /// chose, which may well start out as a copy of A.
    func keepAsCustom() {
        guard case .idle(let split, let plan) = state else { return }
        let on = plan.filter(\.included).map(\.config.exercise.machine)
        let id = Store.customID(split)
        guard !on.isEmpty else { return }
        guard chosenSlot == id || !presets(for: split).contains(where: { $0.exercises == on })
        else { return }
        var plans = doc.plans ?? []
        if let index = plans.firstIndex(where: { $0.id == id }) {
            guard plans[index].exercises != on || plans[index].deletedAt != nil else { return }
            plans[index].exercises = on
            plans[index].deletedAt = nil
            plans[index].updatedAt = Date()
        } else {
            plans.append(SavedPlan(id: id, split: split, name: "Custom", exercises: on,
                                   pushedAt: nil, updatedAt: Date(), deletedAt: nil))
        }
        doc.plans = plans
        syncSoon()
    }

    /// THE CUSTOM PILL. Loads custom if there is one; if not, the list he is
    /// looking at BECOMES custom (2026-10-07: "i should be able to hit custom
    /// at the start when its unset, should be set to current selected list"),
    /// and from there his edits are custom's, not A's.
    public func chooseCustom() {
        guard case .idle(let split, _) = state else { return }
        let id = Store.customID(split)
        if customPlan(for: split) != nil {
            applyPreset(id)
            return
        }
        chosenSlot = id
        keepAsCustom()
        save()
    }

    /// Each finished day of a split, its exercises in the order done, oldest first.
    func daysDone(_ split: Split) -> [[String]] {
        let live = liveSessions.filter { $0.split == split && $0.endTs != nil }
            .sorted { $0.startTs < $1.startTs }
        return live.map { session in
            var order: [String] = []
            for set in doc.sets.filter({ $0.sessionId == session.id }).sorted(by: { $0.seq < $1.seq })
            where !order.contains(set.exercise.machine) {
                order.append(set.exercise.machine)
            }
            return order
        }
    }

    /// WRITE A AND B ONCE, for a first timer only. After that they are HIS -
    /// edited in place on the idle screen or from a chat - and nothing here
    /// ever writes them again (his rule, 2026-10-06: "keep the preset backfill
    /// defaults only for first timers, after they're set then only user can
    /// change them (or mcp)"). That includes one he REMOVED: a tombstoned
    /// preset is a decision, and generating a fresh one over it would undo it.
    func ensurePresets(_ split: Split) {
        let existing = Set((doc.plans ?? []).map(\.id))
        guard Store.presetIDs(split).contains(where: { !existing.contains($0) }) else { return }
        let menu = Store.menu(for: split, gym: lastGym, from: doc)
        let (a, b) = Presets.generate(
            split: split, sessions: daysDone(split),
            menu: menu.map(\.config.exercise.machine),
            fallback: menu.filter(\.included).map(\.config.exercise.machine))
        // STAMPED AT THE EPOCH, NOT NOW. A generated default is a guess, and
        // the merge keeps the later `updatedAt`. Stamped now, a phone launching
        // for the first time would out-date presets he or a chat had already
        // written on the server, and the guess would overwrite the decision.
        // At the epoch, anything deliberate always wins.
        let now = Date(timeIntervalSinceReferenceDate: 0)
        var plans = doc.plans ?? []
        for (id, name, list) in [(Store.presetIDs(split)[0], "A", a), (Store.presetIDs(split)[1], "B", b)]
        where !existing.contains(id) && !list.isEmpty {
            plans.append(SavedPlan(id: id, split: split, name: name, exercises: list,
                                   pushedAt: nil, updatedAt: now, deletedAt: nil))
        }
        doc.plans = plans
    }

    /// THE PRESET THE IDLE LIST IS SHOWING, if it is showing one: the one whose
    /// exercises are exactly the switched-on rows, in order. No flag to keep in
    /// step - a time fit or a new split changes the rows, and the preset
    /// simply stops matching. That IS "clicking outside takes you out".
    public var activePresetID: String? {
        guard case .idle(let split, let plan) = state else { return nil }
        let on = plan.filter(\.included).map(\.config.exercise.machine)
        let matching = slots(for: split).filter { $0.exercises == on }.map(\.id)
        if let chosenSlot, matching.contains(chosenSlot) { return chosenSlot }
        return matching.first
    }

    /// Load a preset onto the idle list: its exercises on, in its order, with
    /// the weights the ordinary proposal would carry; everything else off.
    public func applyPreset(_ id: String) {
        guard case .idle(let split, _) = state,
              let preset = slots(for: split).first(where: { $0.id == id }) else { return }
        let base = Store.baseProposal(for: split, gym: lastGym, from: doc)
        var rows: [PlanItem] = preset.exercises.compactMap { name in
            base.first { $0.config.exercise.machine == name }
                .map { PlanItem(config: $0.config, included: true) }
        }
        guard !rows.isEmpty else { return }
        for item in base where !preset.exercises.contains(item.config.exercise.machine) {
            rows.append(PlanItem(config: item.config, included: false))
        }
        state = .idle(split, plan: rows)
        chosenSlot = id
        save()
    }

    /// The preset that is NOT the last day of this split: the less alike of the
    /// two. A tie goes to the one more like the day before that, so the two
    /// alternate rather than one winning every tie.
    func defaultPresetID(_ split: Split) -> String? {
        let pair = presets(for: split)
        guard pair.count == 2 else { return pair.first?.id }
        let days = daysDone(split).filter { $0.count >= Presets.fullDay }
        guard let last = days.last else { return pair[0].id }
        let la = Presets.likeness(pair[0].exercises, last)
        let lb = Presets.likeness(pair[1].exercises, last)
        if la != lb { return la < lb ? pair[0].id : pair[1].id }
        if days.count >= 2 {
            let before = days[days.count - 2]
            return Presets.likeness(pair[0].exercises, before)
                >= Presets.likeness(pair[1].exercises, before) ? pair[0].id : pair[1].id
        }
        return pair[0].id
    }

    /// On every fresh idle screen: make sure the split has its two presets and
    /// load the default one - unless a chat PUSHED a plan for this split, which
    /// is a deliberate choice and wins.
    public func adoptDefaultPreset() {
        guard case .idle(let split, _) = state else { return }
        ensurePresets(split)
        if let pushed = Store.pushedPlan(for: split, in: doc) {
            if (Store.presetIDs(split) + [Store.customID(split)]).contains(pushed.id) {
                applyPreset(pushed.id)
            }
            save()
            return
        }
        if let id = defaultPresetID(split) { applyPreset(id) }
        save()
        syncSoon()
    }

    /// EDIT IN PLACE: after a toggle or a drag on a preset, the preset becomes
    /// what the list now is. Called with the id that matched BEFORE the edit.
    func rewritePreset(_ id: String) {
        guard case .idle(let split, let plan) = state else { return }
        if id == Store.customID(split) { keepAsCustom(); return }
        guard let index = doc.plans?.firstIndex(where: { $0.id == id }) else { return }
        let on = plan.filter(\.included).map(\.config.exercise.machine)
        guard !on.isEmpty, doc.plans?[index].exercises != on else { return }
        doc.plans?[index].exercises = on
        doc.plans?[index].updatedAt = Date()
        syncSoon()
    }
}
