import Foundation

/// WHAT IS IN THE TANK: "at least N reps" and the rest battery (2026-10-11).
///
/// Both are the e1RM model run the other way. `Estimate` reads a set and says
/// what max it implies; this takes the lift's max and today's fatigue and says
/// what a set at this weight has in it, and how full the tank is while he
/// rests. Plain Foundation and no model types, so it is tested on Linux like the
/// stepper (`swift test --package-path Tests/reach`).
///
/// A READING, NOT ADVICE. The max is the best the log can prove, so it is a
/// floor, and so is everything worked out from it: the screen says "at least",
/// and nothing here says what to do with the number.
public enum Reach {
    /// THE FITBOD DIVISOR, `-6.17 + 4.58 ln(w)`, floored at 1. `Estimate` reads
    /// it from here, so the two directions cannot use two formulas.
    public static func divisor(_ lb: Double) -> Double { max(1, -6.17 + 4.58 * log(max(lb, 1))) }

    /// Reps to failure at `weight` for a lift whose max is `max`, fresh.
    ///
    /// `e1rm = w (1 + (r - 1)^0.85 / k)` solved for `r`. Nil at or above the
    /// max: the max is a floor, so a weight past it says nothing either way, and
    /// a guess there would be a number pretending to know.
    public static func repsToFailure(weight: Double, max: Double) -> Double? {
        guard weight > 0, max > weight else { return nil }
        return 1 + pow((max / weight - 1) * divisor(weight), 1 / 0.85)
    }

    /// WHAT THE SCREEN SAYS: `floor(fresh * (1 - fatigue) * (1 - cold))`, never
    /// under one.
    ///
    /// Checked against his numbers, 2026-10-11: RDL at a max of 280 gives 10 at
    /// 205 and 6 at 225, fresh.
    ///
    /// CHECKED AGAINST HIS LOG, the same day, on every medium, heavy and failure
    /// set (198 of them), each predicted from the sessions before it: with the
    /// MCP's estimate as the max and the cold term below, "at least" was true on
    /// 87 percent of them, about two reps of slack on average. Without the cold
    /// term, 76. With the best-ever max instead of the estimate, 49 - which is
    /// why the max here is the estimate. Warm-up sets cannot test it: an easy
    /// 95x10 squat had far more than three reps left.
    public static func atLeast(weight: Double, max: Double, fatigue: Double,
                               warm: Double = 1) -> Int? {
        repsLeft(weight: weight, max: max, fatigue: fatigue, warm: warm)
            .map { Swift.max(1, Int($0.rounded(.down))) }
    }

    /// The same reading BEFORE the floor: fractional reps, so the battery can
    /// move by the percent while the rest goes on rather than in whole-rep
    /// jumps (his question, 2026-10-11: "why doesn't battery update on each
    /// percentage change?"). The screen's "at least N" is still `atLeast`.
    public static func repsLeft(weight: Double, max: Double, fatigue: Double,
                                warm: Double = 1) -> Double? {
        guard let fresh = repsToFailure(weight: weight, max: max) else { return nil }
        let avail = (1 - min(Swift.max(fatigue, 0), 0.6)) * (1 - cold * (1 - clamp(warm)))
        return fresh * avail
    }

    /// THE MAX HE COULD MAKE RIGHT NOW (ec1rm, "estimated current"): the weight at
    /// which the reps to failure, after today's fatigue, come to one. Solved by
    /// bisection between nothing and the fresh max; equal to the fresh max when
    /// there is no fatigue.
    ///
    /// AN EXTRAPOLATION, and labelled as less sure than the rest: the model was
    /// checked on reps, never on singles, so this is it taken to its end.
    public static func currentMax(max: Double, fatigue: Double) -> Double {
        let avail = 1 - min(Swift.max(fatigue, 0), 0.6)
        guard avail < 1, max > 1 else { return max }
        var low = 1.0, high = max
        for _ in 0..<40 {
            let mid = (low + high) / 2
            let reps = (repsToFailure(weight: mid, max: max) ?? 1) * avail
            if reps > 1 { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    /// THE COLD FIRST SET. His sketch, 2026-10-10, after a 185 squat with no
    /// ramp came in at 5 against a call of 7: a lift's first work is short of
    /// what the tank says until it is warmed, and its own ramp is what warms
    /// it. Up to a quarter off, cold.
    public static let cold = 0.25

    /// How warm a lift is, 0 to 1, from the reps already done on it today, each
    /// counted at its weight's share of the heaviest so far (`rampLoad`). Ten of
    /// those take it most of the way.
    public static func warmth(rampLoad: Double) -> Double {
        1 - exp(-Swift.max(rampLoad, 0) / 10)
    }

    /// The ramp so far: `sum(reps * weight / heaviest so far)` over today's
    /// sets of this lift, in order. The same sum the log was checked with.
    public static func rampLoad(_ sets: [(weight: Double, reps: Int)]) -> Double {
        var top = 0.0, load = 0.0
        for set in sets where set.weight > 0 {
            top = Swift.max(top, set.weight)
            load += Double(set.reps) * set.weight / top
        }
        return load
    }

    /// THE BATTERY, for one lift at one moment.
    ///
    /// `fast` is the share of the tank the last sets took that rest gives back
    /// (it decays with tau, 195s); `slow` is the share that does not come back
    /// today. So the top of the battery is `1 - slow`, lower as the session
    /// goes on, and the charge is what is left under it.
    public struct Battery: Equatable, Sendable {
        /// 0...1, the whole tank.
        public let level: Double
        /// The most it can reach today.
        public let cap: Double
        /// Where READY is: `ready` of the cap.
        public let notch: Double
        public var isReady: Bool { level >= notch - 1e-9 }
    }

    /// His one preference: the charge that counts as ready. At his constants
    /// 80 percent lands at about 1:55 after one hard set and 3:00 after two,
    /// which is his three minute habit by the third.
    public static let ready = 0.8

    public static func battery(fast: Double, slow: Double, ready: Double = ready) -> Battery {
        let cap = 1 - clamp(slow)
        let level = Swift.max(0, cap - clamp(fast))
        return Battery(level: level, cap: cap, notch: ready * cap)
    }

    /// Seconds from NOW until the battery reaches the notch, given the fast
    /// share now. Zero when it is already there.
    ///
    /// `level >= ready * cap` is `fast <= (1 - ready) * cap`, and fast decays as
    /// `fast * exp(-t / tau)`.
    public static func secondsToReady(fast: Double, slow: Double, ready: Double = ready,
                                      tau: Double = 195) -> Double {
        let limit = (1 - ready) * (1 - clamp(slow))
        guard fast > limit, limit > 0 else { return 0 }
        return tau * log(fast / limit)
    }

    private static func clamp(_ x: Double) -> Double { min(Swift.max(x, 0), 1) }
}
