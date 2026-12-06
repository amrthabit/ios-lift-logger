import Foundation

/// THE FATIGUE-AWARE e1RM, ON THE PHONE (2026-10-07).
///
/// A PORT of `server/estimate.py`, which is the source: its docstring has the
/// model and the backtest that chose these numbers (held-out miss 2.08 reps
/// against 2.55 with no fatigue model). Ported because the phone shows the
/// line at the gym, where there is no network. CHANGE ONE, CHANGE BOTH - the
/// MCP and the phone must not disagree about the same set.
///
/// It reverses SPEC's "no 1RM" for one line only, by his call: while resting
/// after a set, `e1rm 257  +10.7% vs last 5`. An estimate, not an attempt -
/// he does not do maxes - and data, not a suggestion.
public enum Estimate {
    // Params, as chosen in estimate.py.
    static let rirEasy = 3.0, rirMedium = 1.0
    static let fast = 0.36, tau = 195.0, slow = 0.03
    static let fatigueCap = 0.6
    public static let bodyweightDefault = 174.0

    static let cost: [Feel: Double] = [.failure: 1, .heavy: 1, .medium: 0.8, .easy: 0.4, .tooEasy: 0]

    static let bodyShare: [String: Double] = [
        "dips": 0.95, "wide grip pull ups": 0.95, "semi-sup pull ups": 0.95,
        "close grip pull ups": 0.95, "pushups": 0.64, "bodyweight squat": 0.7,
        "deficit single leg squat": 0.8,
    ]

    /// Primary muscle at 1, helpers below it. Same table as estimate.py.
    static let muscles: [String: [String: Double]] = [
        "incline barbell": ["chest": 1, "shoulders": 0.5, "triceps": 0.5],
        "flat dumbbell": ["chest": 1, "shoulders": 0.5, "triceps": 0.5],
        "flat barbell bench": ["chest": 1, "shoulders": 0.5, "triceps": 0.5],
        "incline dumbbell": ["chest": 1, "shoulders": 0.5, "triceps": 0.5],
        "machine fly": ["chest": 1, "shoulders": 0.3],
        "dips": ["chest": 1, "triceps": 0.5, "shoulders": 0.5],
        "pushups": ["chest": 1, "triceps": 0.5, "shoulders": 0.3],
        "overhead dumbbell": ["shoulders": 1, "triceps": 0.5],
        "shoulder press machine": ["shoulders": 1, "triceps": 0.5],
        "overhead press machine": ["shoulders": 1, "triceps": 0.5],
        "lateral raise seated DB": ["shoulders": 1],
        "lateral raise machine": ["shoulders": 1],
        "overhead ext EZ": ["triceps": 1],
        "pushdown V bar": ["triceps": 1],
        "captains chair knee raise": ["core": 1],
        "wrist curl": ["forearms": 1],
        "wrist extension": ["forearms": 1],
        "dead hang": ["forearms": 1, "lats": 0.3],
        "wide grip pull ups": ["lats": 1, "biceps": 0.5, "upperBack": 0.5],
        "semi-sup pull ups": ["lats": 1, "biceps": 0.5, "upperBack": 0.5],
        "close grip pull ups": ["lats": 1, "biceps": 0.5, "upperBack": 0.5],
        "lat pulldown": ["lats": 1, "biceps": 0.5],
        "barbell row": ["upperBack": 1, "lats": 0.5, "biceps": 0.5, "lowerBack": 0.3],
        "single arm DB row": ["upperBack": 1, "lats": 0.5, "biceps": 0.5],
        "rear delt flye": ["rearDelts": 1, "upperBack": 0.3],
        "face pulls": ["rearDelts": 1, "upperBack": 0.5],
        "back extension": ["lowerBack": 1, "glutes": 0.5, "hamstrings": 0.5],
        "EZ curl": ["biceps": 1, "forearms": 0.5],
        "hammer curls": ["biceps": 1, "forearms": 0.5],
        "reverse curl EZ": ["forearms": 1, "biceps": 0.5],
        "shrugs": ["upperBack": 1, "forearms": 0.3],
        "farmer hold": ["forearms": 1, "upperBack": 0.3],
        "neck isometrics": ["neck": 1],
        "squat": ["quads": 1, "glutes": 0.5, "adductors": 0.3, "lowerBack": 0.3],
        "leg press": ["quads": 1, "glutes": 0.5],
        "leg extension": ["quads": 1],
        "bodyweight squat": ["quads": 1, "glutes": 0.5],
        "deficit single leg squat": ["quads": 1, "glutes": 0.5],
        "RDL": ["hamstrings": 1, "glutes": 0.5, "lowerBack": 0.5],
        "seated leg curl": ["hamstrings": 1],
        "lying leg curl": ["hamstrings": 1],
        "hip thrust": ["glutes": 1, "hamstrings": 0.3],
        "standing calf": ["calves": 1],
        "horizontal calf": ["calves": 1],
        "seated calf bent knee": ["calves": 1],
        "hip abduction": ["abductors": 1],
        "adductor machine": ["adductors": 1],
    ]

    static func rir(_ feel: Feel?) -> Double? {
        switch feel {
        case .easy: return rirEasy
        case .medium: return rirMedium
        case .heavy, .failure: return 0
        default: return nil
        }
    }

    static func divisor(_ lb: Double) -> Double { Reach.divisor(lb) }

    /// Fitbod's formula, arXiv 2603.17495, in pounds.
    public static func oneRepMax(_ lb: Double, repsToFailure: Double) -> Double {
        let r = max(1, repsToFailure)
        return lb * (1 + pow(r - 1, 0.85) / divisor(lb))
    }

    /// THE REPLAY. Every set, in order, with the fatigue it was done under and
    /// its load in pounds on the body; the tanks reset at each new session and
    /// the fast one drains with the rest between sets. `sessionMaxes`, the
    /// estimate and the live tank all walk THIS, so they cannot drift apart -
    /// and it is `annotate` in estimate.py, line for line. Returns the tanks as
    /// they stood after the last set, and when that set ended.
    @discardableResult
    static func walk(sessions: [Session], sets: [LiftSet],
                     visit: (LiftSet, _ load: Double, _ fatigue: Double) -> Void)
        -> (fast: [String: Double], slow: [String: Double], lastAt: Date?) {
        let live = Dictionary(sessions.filter { $0.deletedAt == nil }.map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        let ordered = sets.filter { live[$0.sessionId] != nil }
            .sorted { (live[$0.sessionId]!.startTs, $0.seq) < (live[$1.sessionId]!.startTs, $1.seq) }
        var fastTank: [String: Double] = [:], slowTank: [String: Double] = [:]
        var session: String?
        var lastAt: Date?
        for set in ordered {
            guard let day = live[set.sessionId] else { continue }
            // What load_sets keeps, and nothing else.
            let load: Double
            switch set.unit {
            case .platesPerSide: continue
            case .bodyweight:
                guard let share = bodyShare[set.exercise.machine] else { continue }
                // Plus what he hung on himself: `weight` on a bw set is
                // ADDED weight, 0 when nothing (2026-10-11). As estimate.py.
                load = (day.bodyweight ?? bodyweightDefault) * share + set.weight
            case .lb: load = set.weight
            }
            guard load > 0, set.reps > 0 else { continue }
            if set.reps <= 1, set.feel == nil || set.feel == .tooEasy { continue }   // ghosts

            if set.sessionId != session {
                session = set.sessionId
                fastTank = [:]; slowTank = [:]; lastAt = nil
            }
            if let lastAt {
                let gap = set.restS.flatMap { $0 > 0 && $0 < 3600 ? Double($0) : nil }
                    ?? max(0, set.at.timeIntervalSince(lastAt))
                let decay = exp(-gap / tau)
                fastTank = fastTank.mapValues { $0 * decay }
            }
            let map = muscles[set.exercise.machine] ?? [set.exercise.machine: 1]
            let total = map.values.reduce(0, +)
            let fatigue = min(fatigueCap, map.reduce(0) { $0 + $1.value * ((fastTank[$1.key] ?? 0) + (slowTank[$1.key] ?? 0)) } / total)
            visit(set, load, fatigue)
            let c = set.feel.flatMap { cost[$0] } ?? 0.6
            for (m, w) in map {
                fastTank[m, default: 0] += fast * c * w
                slowTank[m, default: 0] += slow * c * w
            }
            lastAt = set.at
        }
        return (fastTank, slowTank, lastAt)
    }

    static func freshMax(_ set: LiftSet, load: Double, fatigue: Double) -> Double? {
        guard let rir = rir(set.feel) else { return nil }
        return oneRepMax(load, repsToFailure: (Double(set.reps) + rir) / (1 - fatigue))
    }

    /// Each (session, exercise)'s best fatigue-corrected max. One pass.
    public static func sessionMaxes(sessions: [Session], sets: [LiftSet]) -> [String: [String: Double]] {
        var out: [String: [String: Double]] = [:]
        walk(sessions: sessions, sets: sets) { set, load, fatigue in
            guard let max = freshMax(set, load: load, fatigue: fatigue) else { return }
            out[set.sessionId, default: [:]][set.exercise.machine] =
                Swift.max(out[set.sessionId]?[set.exercise.machine] ?? 0, (max * 10).rounded() / 10)
        }
        return out
    }

    /// THE ESTIMATE, as the MCP reports it: `estimates()` in estimate.py.
    ///
    /// Each session's best set by max x trust (a heavy 8 says more than an easy
    /// 15: easy 0.4, medium 0.8, heavy and failure 1, halved past 12 reps),
    /// then the mean of those maxes weighted by trust and recency, with a 21
    /// day half life. This, not the best ever, is what "at least N reps" is
    /// worked from: against his log the all-time best called too many reps on
    /// half his working sets, because one lucky day sets it.
    public static func estimate(of machine: String, sessions: [Session], sets: [LiftSet],
                                now: Date) -> Double? {
        let quality: [Feel: Double] = [.failure: 1, .heavy: 1, .medium: 0.8, .easy: 0.4]
        var days: [String: (max: Double, trust: Double, at: Date)] = [:]
        // EVERY set is replayed, not just this lift's: the lifts before it on a
        // day are what tired it, and the estimate corrects for exactly that.
        walk(sessions: sessions, sets: sets) { set, load, fatigue in
            guard set.exercise.machine == machine,
                  let max = freshMax(set, load: load, fatigue: fatigue) else { return }
            let trust = (set.feel.flatMap { quality[$0] } ?? 0) * (set.reps <= 12 ? 1 : 0.5)
            if let held = days[set.sessionId], held.max * held.trust >= max * trust { return }
            days[set.sessionId] = (max, trust, set.at)
        }
        var sum = 0.0, weight = 0.0
        for day in days.values {
            let w = day.trust * pow(0.5, now.timeIntervalSince(day.at) / 86_400 / 21)
            sum += day.max * w
            weight += w
        }
        return weight > 0 ? sum / weight : nil
    }

    /// THE TANK RIGHT NOW, for one exercise: the fast and slow shares of its
    /// muscles that today's sets have taken, the fast one drained by the time
    /// since the last set ended. What the battery draws.
    public static func tanks(for machine: String, session: Session, sets: [LiftSet],
                             now: Date) -> (fast: Double, slow: Double) {
        let state = walk(sessions: [session], sets: sets.filter { $0.sessionId == session.id }) { _, _, _ in }
        let gap = state.lastAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        let decay = exp(-gap / tau)
        let map = muscles[machine] ?? [machine: 1]
        let total = map.values.reduce(0, +)
        let fast = map.reduce(0) { $0 + $1.value * (state.fast[$1.key] ?? 0) * decay } / total
        let slow = map.reduce(0) { $0 + $1.value * (state.slow[$1.key] ?? 0) } / total
        return (fast, slow)
    }

    /// THE LINE, for one exercise in the open session: today's best so far,
    /// and its change against the mean of the last five sessions that did it.
    public struct Line: Sendable {
        public let e1rm: Double
        /// Nil until there are three earlier sessions: "+27.9% vs last 1" is noise.
        public let change: Double?
        public let over: Int
        /// Bodyweight lifts show only the change: a dip "e1rm" includes him.
        public let bodyweight: Bool
    }

    public static func line(for machine: String, today: String,
                            sessions: [Session], sets: [LiftSet]) -> Line? {
        let maxes = sessionMaxes(sessions: sessions, sets: sets)
        guard let now = maxes[today]?[machine] else { return nil }
        let earlier = sessions
            .filter { $0.deletedAt == nil && $0.id != today }
            .sorted { $0.startTs > $1.startTs }
            .compactMap { maxes[$0.id]?[machine] }
            .prefix(5)
        let bodyweight = sets.last { $0.exercise.machine == machine }?.unit == .bodyweight
        guard earlier.count >= 3 else {
            return Line(e1rm: now, change: nil, over: earlier.count, bodyweight: bodyweight)
        }
        let mean = earlier.reduce(0, +) / Double(earlier.count)
        return Line(e1rm: now, change: (now / mean - 1) * 100, over: earlier.count, bodyweight: bodyweight)
    }
}
