import Foundation

/// THE STATE MACHINE. The app is a wrapper around this and nothing else.
///
/// Walking a real leg day through the first version broke it in four places, and
/// this file is the answer to each:
///
/// 1. **Opening the app knew nothing.** It offered "Start" and hardcoded push at
///    one gym. It now proposes the next split in the continuum, the gym, and the
///    lead exercise, all as one editable proposal.
/// 2. **Weight could not change between sets.** The Sep 4 squats ran 95, 95,
///    115, 135, 150, 135 - it changes almost every set - so "carry forward" as a
///    fixed rule was simply wrong. `config` is now a real state in the loop and
///    the carried values are its defaults, not its verdict.
/// 3. **An exercise could not be ended.** There was no way to leave squats and
///    start RDLs. `endExercise` is a first-class transition.
/// 4. **A mistap was permanent.** Every transition is now undoable.

/// One row of the idle screen: an exercise, and whether it is in today's plan.
public struct PlanItem: Codable, Equatable, Sendable {
    public var config: SetConfig
    public var included: Bool

    public init(config: SetConfig, included: Bool) {
        self.config = config
        self.included = included
    }
}

/// What the next set will be. Carried forward, edited freely.
public struct SetConfig: Codable, Equatable, Sendable {
    public var exercise: Exercise
    public var weight: Double
    public var unit: Unit

    public init(exercise: Exercise, weight: Double, unit: Unit) {
        self.exercise = exercise
        self.weight = weight
        self.unit = unit
    }

    /// How the weight reads. `bw` for bodyweight, never `0`; `bw+25` with
    /// weight added.
    public var weightLabel: String {
        switch unit {
        case .bodyweight: return bodyweightText(weight, machine: exercise.machine)
        case .platesPerSide: return "\(weightText(weight))/side"
        case .lb: return "\(Shown.number(weight, machine: exercise.machine)) \(Shown.suffix(exercise.machine))"
        }
    }

    /// How this weight reads in a SET LINE: `100`, `bw`, `3/side`.
    ///
    /// No unit suffix, exactly like `LiftSet.weightLabel`. `weightLabel` above
    /// says "100 lb" because it labels a CONTROL, where the unit is the point. A
    /// log line must not, or the pending row would read `100 lbx8` and then
    /// change shape the moment the set was recorded - which is precisely what
    /// the append-only stack exists to prevent.
    /// `lineLabel` for the giant number: quarters as one glyph.
    public var heroLabel: String {
        switch unit {
        case .lb: return Shown.compact(weight, machine: exercise.machine)
        case .bodyweight where weight > 0: return "bw+" + Shown.compact(weight, machine: exercise.machine)
        case .bodyweight where weight < 0: return "bw-" + Shown.compact(-weight, machine: exercise.machine)
        default: return lineLabel
        }
    }

    public var lineLabel: String {
        switch unit {
        case .bodyweight: return bodyweightText(weight, machine: exercise.machine)
        case .platesPerSide: return "\(weightText(weight))/side"
        case .lb: return Shown.number(weight, machine: exercise.machine)
        }
    }

    /// HOW FAR ONE PRESS MOVES THE WEIGHT, IN THE DIRECTION IT IS GOING.
    ///
    /// 5lb at 20 and above, 2.5lb below it, which is how the dumbbells are
    /// actually made: 2.5s at the light end and 5s once they are worth having.
    /// One plate a side where plates are the unit.
    ///
    /// THE DIRECTION MATTERS AT THE BOUNDARY. Going down from 20 uses 2.5,
    /// because the number being moved TO is below 20; going up from 20 uses 5.
    /// Deciding on the current value alone would make 20 a one-way door.
    ///
    /// IT LIVES HERE BECAUSE THERE ARE TWO STEPPERS NOW. The one that sets the
    /// next set and the one that corrects a recorded one had a copy each, and
    /// the copy lost the direction rule - so a press up from 20 moved 2.5 and
    /// every weight after it sat half a step off the grid the plates are on. He
    /// found it at 77.5lb. A ladder with two implementations has two ladders.
    public static func weightStep(from weight: Double, unit: Unit, up: Bool) -> Double {
        if unit == .platesPerSide { return 1 }
        return (up ? weight >= 20 : weight > 20) ? 5 : 2.5
    }

    /// EVERY UNIT GETS THE STEPPER (2026-10-11). Bodyweight had none, having
    /// no weight to pick; now its stepper sets ADDED weight - a belt, a vest -
    /// from 0, which reads as plain `bw`. It also means swiping between a
    /// bodyweight exercise and a weighted one no longer pulls the stepper out
    /// from under the thumb.
    public var isAdjustable: Bool { true }
}

/// Every state the app can be in. There are six and that is the whole app.
public enum Machine: Codable, Equatable, Sendable {
    /// No session, and a PROPOSAL for the next one.
    ///
    /// Idle is never empty: it always carries the day it thinks is next and the
    /// exercise it thinks should lead. Both are recommendations and both are
    /// tappable, which is the only way "he picks the lead" can be true without
    /// the choice living in view state where the machine cannot see it.
    case idle(Split, plan: [PlanItem])
    /// Ready for the next set, and resting if a set came before it.
    ///
    /// READY AND RESTING USED TO BE TWO STATES. They merged once rest started at
    /// the end of the set rather than at the end of the questions: at that point
    /// "resting" and "about to lift" describe the same moment, and splitting
    /// them meant a `next set` button whose only job was to move between two
    /// screens that wanted the same controls.
    ///
    /// `restSince` is nil for the first set of a session, when there is nothing
    /// to have rested from.
    case ready(SetConfig, restSince: Date?)
    /// A set is happening. The clock is running and that is the tempo record.
    case lifting(SetConfig, startedAt: Date)
    /// Set over, waiting on a rep count. THE REST CLOCK IS ALREADY RUNNING from
    /// `endedAt` - he is resting while he answers, which is what actually
    /// happens in a gym.
    case count(SetConfig, startedAt: Date, endedAt: Date)
    /// Reps known, waiting on a feel. The set is NOT recorded until this lands.
    case feel(SetConfig, reps: Int, durationS: Int, endedAt: Date)
    /// The day is over and this is what it came to. One last look before it is
    /// filed away, because `end session` should not be the last thing that
    /// happens with nothing shown for it.
    case summary(String)

    /// The name shown at the top of the screen. The app says which state it is
    /// in, always, because that is what makes it legible as a machine.
    public var name: String {
        switch self {
        case .idle: return "IDLE"
        case .ready(_, let since): return since == nil ? "READY" : "RESTING"
        case .lifting: return "LIFTING"
        case .count: return "COUNT"
        case .feel: return "FEEL"
        case .summary: return "DONE"
        }
    }

    /// When the rest clock started, if one is running.
    ///
    /// Rest begins the moment the set ENDS, so it runs through COUNT and FEEL as
    /// well as READY. He is resting while he answers the questions, and the
    /// clock should say so.
    public var restSince: Date? {
        switch self {
        case .idle: return nil
        case .ready(_, let since): return since
        case .lifting: return nil
        case .count(_, _, let endedAt): return endedAt
        case .feel(_, _, _, let endedAt): return endedAt
        case .summary: return nil
        }
    }

    public var config: SetConfig? {
        switch self {
        // The lead IS the first included exercise. There is no separate lead
        // to pick, which is why picking one stopped being a thing.
        case .idle(_, let plan): return plan.first(where: { $0.included })?.config
        case .ready(let c, _): return c
        case .lifting(let c, _): return c
        case .count(let c, _, _): return c
        case .feel(let c, _, _, _): return c
        case .summary: return nil
        }
    }
}

/// A transition, named. The buttons in the app ARE this list.
public enum Move: Equatable, Sendable {
    /// Uses whatever idle is currently proposing.
    case startSession
    case pickSplit(Split)
    /// Include or exclude one exercise on the idle screen.
    case toggleExercise(Int)
    /// Reorder the idle screen. The first included row becomes the lead.
    case moveExercise(from: IndexSet, to: Int)
    case startSet
    case endSet
    case reps(Int)
    case feel(Feel)
    case endExercise
    case endSession
    /// Leave the summary and go back to idle.
    case finish
    case edit(SetConfig)
    /// Jump straight to any exercise in the day. The timeline is tappable.
    case pickExercise(SetConfig)

    /// The mark that goes with the word, on the buttons that carry one. Nil for
    /// the moves that are drawn as a number, a word in a list, or a pill - a
    /// rep count with a symbol beside it would be an icon for "7".
    public var symbol: String? {
        switch self {
        case .startSession, .startSet: return "play.fill"
        case .endSet: return "stop.fill"
        case .endExercise: return "forward.end.fill"
        case .endSession: return "flag.checkered"
        case .finish: return "checkmark"
        default: return nil
        }
    }

    public var label: String {
        switch self {
        case .startSession: return "start"
        case .pickSplit(let s): return s.rawValue
        case .toggleExercise: return "toggle"
        case .moveExercise: return "reorder"
        case .startSet: return "start set"
        case .endSet: return "end set"
        case .reps(let n): return "\(n)"
        case .feel(let f): return f.rawValue
        case .endExercise: return "next exercise"
        case .endSession: return "end session"
        case .finish: return "done"
        case .edit: return "edit"
        case .pickExercise(let c): return c.exercise.machine
        }
    }
}

/// The plan, as a constant in code.
///
/// NO PROGRAM BUILDER - generic template editors are where trackers go to die.
/// The order here is the triplet continuum from `~/health/lift/program.md`, and
/// it is what `endExercise` walks along. Squat is first on legs and never
/// rotates; the lead of the other two days rotates by triplet, which is why the
/// first entry of push and pull is the one that moves.
public enum Plan {
    /// Every exercise he has a number for, per day, with the five that are ON.
    ///
    /// Weights start at zero in this public copy; set your own. They are only the FIRST proposal: once a day of this split has been
    /// done, `Store.proposal` uses that day instead, which is what keeps these
    /// from going stale.
    ///
    /// The five `true` rows are the triplet continuum's day. Everything else is
    /// off but available - things he does sometimes (machine fly, hammer curls),
    /// things that rotate in (flat barbell bench, close grip pull ups), and
    /// things that are his but not on the main list (grip work, tibs, neck).
    ///
    /// EVERYTHING HE HAS EVER LOGGED IS HERE, including the ones he cut: face
    /// pulls, single arm DB row, hip thrust. They are off
    /// by default and that is the whole point - a cut exercise is a decision,
    /// not a deletion, and the day he wants one back it should be a tap rather
    /// than a code change.
    public static func day(for split: Split, gym: String) -> [PlanItem] {
        func on(_ m: String, _ w: Double, _ u: Unit) -> PlanItem {
            PlanItem(config: SetConfig(exercise: Exercise(machine: m, gym: gym),
                                       weight: w, unit: u), included: true)
        }
        func off(_ m: String, _ w: Double, _ u: Unit) -> PlanItem {
            PlanItem(config: SetConfig(exercise: Exercise(machine: m, gym: gym),
                                       weight: w, unit: u), included: false)
        }

        switch split {
        case .push:
            return [
                on("incline barbell", 0, .lb),
                on("flat dumbbell", 0, .lb),
                on("dips", 0, .bodyweight),
                on("lateral raise seated DB", 0, .lb),
                on("overhead ext EZ", 0, .lb),
                off("flat barbell bench", 0, .lb),
                off("incline dumbbell", 0, .lb),
                off("overhead dumbbell", 0, .lb),
                off("machine fly", 0, .lb),
                off("shoulder press machine", 0, .lb),
                off("lateral raise machine", 0, .lb),
                off("pushdown V bar", 0, .lb),
                // The PUSHUP TEST, from `~/health`: pushups to failure at the
                // end of a session to grade how hard it actually was. A fresh set is long; a fully emptied session leaves very few. It is a set
                // like any other, so it is logged like one.
                off("pushups", 0, .bodyweight),
                off("captains chair knee raise", 0, .bodyweight),
                off("overhead press machine", 0, .lb),
                off("wrist curl", 0, .lb),
                off("wrist extension", 0, .lb),
                off("dead hang", 0, .bodyweight),
            ]
        case .pull:
            return [
                on("wide grip pull ups", 0, .bodyweight),
                on("semi-sup pull ups", 0, .bodyweight),
                on("barbell row", 0, .lb),
                on("back extension", 0, .lb),
                on("EZ curl", 0, .lb),
                off("close grip pull ups", 0, .bodyweight),
                off("lat pulldown", 0, .lb),
                off("rear delt flye", 0, .lb),
                off("hammer curls", 0, .lb),
                off("shrugs", 0, .lb),
                off("reverse curl EZ", 0, .lb),
                off("farmer hold", 0, .lb),
                off("neck isometrics", 0, .bodyweight),
                off("face pulls", 0, .lb),
                off("single arm DB row", 0, .lb),
            ]
        case .legs:
            return [
                on("squat", 0, .lb),
                on("RDL", 0, .lb),
                on("leg press", 3, .platesPerSide),
                on("standing calf", 0, .lb),
                on("leg extension", 0, .lb),
                off("seated leg curl", 0, .lb),
                off("lying leg curl", 0, .lb),
                off("hip abduction", 0, .lb),
                off("adductor machine", 0, .lb),
                off("seated calf bent knee", 0, .lb),
                off("horizontal calf", 0, .lb),
                // Its own row, NOT the barbell squat at zero. The key is the
                // machine, and a bodyweight squat is a different movement with
                // its own rep range - folding it into `squat` would put 20s next
                // to 8s on the same progression line and make both meaningless.
                off("bodyweight squat", 0, .bodyweight),
                off("deficit single leg squat", 0, .bodyweight),
                off("hip thrust", 0, .lb),
            ]
        }
    }

    /// Just the configs, in order. Used where the included flag does not matter.
    public static func exercises(for split: Split, gym: String) -> [SetConfig] {
        day(for: split, gym: gym).map(\.config)
    }

    /// Neighbours within a CHOSEN order, not the constant above.
    ///
    /// The constant is only ever the starting proposal now. Once he has built
    /// the day on the idle screen, that order is what `next exercise` walks and
    /// what the timeline draws.
    public static func previous(before current: Exercise, in order: [SetConfig]) -> SetConfig? {
        guard let index = order.firstIndex(where: { $0.exercise.machine == current.machine }),
              index > 0 else { return nil }
        return order[index - 1]
    }

    public static func next(after current: Exercise, in order: [SetConfig]) -> SetConfig? {
        guard let index = order.firstIndex(where: { $0.exercise.machine == current.machine }) else {
            return nil
        }
        let following = index + 1
        return following < order.count ? order[following] : nil
    }
}

public extension Machine {
    /// At READY, the weight is the screen's giant number, so the card leaves it out.
    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

public extension Machine {
    /// Reps or feel: the two questions asked of him after a set.
    var isAnswering: Bool {
        switch self {
        case .count, .feel: return true
        default: return false
        }
    }
}
