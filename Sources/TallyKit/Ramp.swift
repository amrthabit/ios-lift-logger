import Foundation

/// THE WARM-UP RAMP, worked back from the top set (GitHub #7).
///
/// ON A BARBELL, THE RAMP IS PLATES, NOT PERCENTAGES. The first version took
/// half, seventy and eighty five percent of the top and rounded to 5lb, which
/// for a 165 squat said 85, 115, 140 - three numbers that each need a little
/// pile of odd plates. His words: "fix them to sensible ones, like 95 > 135 >
/// 155 and such, easier to load". A real ramp walks the loads a bar is built
/// from: 95 (a 25 a side), 135 (a 45), 185, 225 - then one small jump near the
/// top with 10s or 5s, which is how 155 gets in.
///
/// So a barbell ramp is the last two plate landmarks below the top, plus that
/// landmark with 10s (or 5s) on when it still sits clear of the top. Five reps
/// on the first step, three after: his 95x5 135x3 155x3 before a 165 squat.
///
/// EVERYTHING ELSE KEEPS PERCENTAGES, rounded to 5lb: a dumbbell rack and a pin
/// stack go up in fives, so there is nothing to "load".
///
/// POUNDS ONLY: plates per side has nothing between whole plates, and
/// bodyweight has nothing to ramp at all.
public enum Ramp {
    public struct Step: Equatable, Sendable {
        public let weight: Double
        public let reps: Int
    }

    /// The lifts done on a straight 45lb bar. Curated, like everything that
    /// decides what he walks up to; the EZ bar is not on it (it is light, and
    /// its curls do not ramp).
    /// WHERE THE RAMP SHOWS WITHOUT BEING ASKED: the big lifts, his words -
    /// "squats, bench, and deadlifts basically". Everything else is hidden
    /// until he turns it on for that exercise in `more`.
    public static let shownByDefault: Set<String> = [
        "squat", "RDL", "flat barbell bench", "incline barbell",
    ]

    static let barbell: Set<String> = [
        "squat", "RDL", "incline barbell", "flat barbell bench", "barbell row", "hip thrust",
    ]

    /// Bar plus pairs of big plates: 25s, then 45s, then 45s and 25s.
    static let landmarks: [Double] = [95, 135, 185, 225, 275, 315, 365, 405]

    static let shape: [(Double, Int)] = [(0.5, 5), (0.7, 3), (0.85, 2)]

    /// The warm-up sets before `top`, lightest first. Empty when the top is too
    /// light to need one.
    public static func steps(top: Double, unit: Unit, machine: String) -> [Step] {
        guard unit == .lb, top >= 40 else { return [] }
        if barbell.contains(machine) { return plates(top: top) }
        var out: [Step] = []
        for (fraction, reps) in shape {
            let weight = (top * fraction / 5).rounded() * 5
            guard weight >= 20, weight < top, weight != out.last?.weight else { continue }
            out.append(Step(weight: weight, reps: reps))
        }
        return out
    }

    /// A step has to sit at least this far under the top, or it is not a
    /// warm-up, it is the work set with a plate missing.
    static let clearance: Double = 10

    static func plates(top: Double) -> [Step] {
        var weights = Array(landmarks.filter { $0 <= top - clearance }.suffix(2))
        // One small jump on the last landmark: 20 (a 10 a side), else 10.
        if let last = weights.last {
            if let small = [20.0, 10.0].map({ last + $0 }).first(where: { $0 <= top - clearance }) {
                weights.append(small)
            }
        }
        return weights.enumerated().map { Step(weight: $1, reps: $0 == 0 ? 5 : 3) }
    }
}
