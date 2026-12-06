import Foundation

/// HOW A DAY'S WORK ON ONE LIFT COMPARED WITH WHAT THE LOG EXPECTED
/// (2026-10-11, his ask: "when done with exercise, show surprise vs e1rm").
///
/// The expectation is the estimate as it stood BEFORE that day: this gym's
/// earlier sessions only, the same model the MCP reports (`Estimate.estimate`).
/// Each set is then read against it - the max it implies, the fatigue it was
/// done under, and the reps the model would have called at that weight - and
/// the day's surprise is its best implied max against the expectation.
///
/// A READING, NOT A VERDICT (INVARIANTS 26): it says what happened against what
/// was expected, and nothing about what to do next.
public struct LiftReading: Sendable, Identifiable {
    public var id: UUID { lift.id }
    public let lift: LiftSet
    /// Pounds on the body for this set.
    public let load: Double
    /// 0 fresh to 0.6, the fatigue it was done under.
    public let fatigue: Double
    /// The max this set implies, fatigue corrected. Nil for warm-ups and
    /// unmarked sets, which carry none.
    public let implied: Double?
    /// The reps the expectation said it had in it, from the day's start.
    public let called: Int?
}

public struct LiftDay: Sendable {
    /// The estimate before this day. Nil on a first time at this gym.
    public let expected: Double?
    /// The day's best implied max.
    public let best: Double?
    public let sets: [LiftReading]

    /// Best against expected, as a fraction: 0.04 is four percent above.
    public var surprise: Double? {
        guard let expected, let best, expected > 0 else { return nil }
        return best / expected - 1
    }
}

public extension Store {
    func liftDay(session: Session, machine: String) -> LiftDay {
        let earlier = liveSessions.filter { $0.gym == session.gym && $0.startTs < session.startTs }
        let expected = Estimate.estimate(of: machine, sessions: earlier, sets: doc.sets,
                                         now: session.startTs)
        let mine = doc.sets.filter { $0.sessionId == session.id }
        var readings: [LiftReading] = []
        // The whole day is replayed, not just this lift: the lifts before it are
        // what tired it.
        Estimate.walk(sessions: [session], sets: mine) { set, load, fatigue in
            guard set.exercise.machine == machine else { return }
            let implied = Estimate.freshMax(set, load: load, fatigue: fatigue)
            let called = expected.flatMap {
                Reach.atLeast(weight: load, max: $0, fatigue: fatigue)
            }
            readings.append(LiftReading(lift: set, load: load, fatigue: fatigue,
                                        implied: implied, called: called))
        }
        // Warm-ups and the rest that the replay skips (plates, ghosts) are still
        // sets he did: list them, with nothing read from them.
        let seen = Set(readings.map(\.lift.id))
        for set in mine where set.exercise.machine == machine && !seen.contains(set.id) {
            readings.append(LiftReading(lift: set, load: set.weight, fatigue: 0,
                                        implied: nil, called: nil))
        }
        readings.sort { $0.lift.seq < $1.lift.seq }
        return LiftDay(expected: expected, best: readings.compactMap(\.implied).max(),
                       sets: readings)
    }
}

public extension Store {
    /// THE DAY'S STRENGTH AGAINST EXPECTED: each exercise's surprise, weighted
    /// by its set count, with how many exercises had one. One reading for the
    /// day screen, the copied text and the shared picture (2026-10-11).
    func strength(of session: Session) -> (change: Double, exercises: Int)? {
        var sum = 0.0, weight = 0.0, count = 0
        for line in breakdown(of: session) {
            guard let change = liftDay(session: session, machine: line.machine).surprise else { continue }
            let w = Double(max(1, line.sets.count))
            sum += change * w
            weight += w
            count += 1
        }
        return weight > 0 ? (sum / weight, count) : nil
    }
}

// MARK: - PRs and last time (2026-10-11)

public extension Store {
    /// WHAT A SET BEAT, judged against every set of its exercise BEFORE it -
    /// the PR flash's own rule (`Progress.record`), read back for any day. Live
    /// sessions only, as everywhere.
    func record(for set: LiftSet) -> Progress.Record? {
        let live = Set(liveSessions.map(\.id))
        let earlier = doc.sets.filter {
            $0.exercise == set.exercise && $0.at < set.at && live.contains($0.sessionId)
        }
        return Progress.record(set, against: earlier)
    }

    /// The last live session before this one with this exercise at this gym.
    func lastTime(of machine: String, before session: Session) -> Session? {
        let withIt = Set(doc.sets.filter { $0.exercise.machine == machine && $0.exercise.gym == session.gym }
            .map(\.sessionId))
        return liveSessions
            .filter { withIt.contains($0.id) && $0.startTs < session.startTs }
            .max { $0.startTs < $1.startTs }
    }

    /// A day's top set of one exercise: heaviest, then most reps.
    func topSet(of machine: String, in session: Session) -> LiftSet? {
        doc.sets.filter { $0.sessionId == session.id && $0.exercise.machine == machine }
            .max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }
}
