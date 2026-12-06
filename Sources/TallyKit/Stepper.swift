import Foundation

/// THE WEIGHT STEPPER'S ARITHMETIC, with nothing else in it (2026-10-08).
///
/// Plain Foundation and no other type from this module, so it compiles on its
/// own and is unit tested on Linux: `swift test --package-path Tests/stepper`.
/// It was inline in the session view and got two bugs past the phone, both
/// his reports the same day:
///
/// - Flipping lb/kg kept the halving from an earlier plus-then-minus, so
///   145lb -> 65kg, plus gave 65.65 (a quarter step) instead of 67.5.
/// - The flip itself left odd numbers (61.25kg) instead of snapping.
///
/// Weights are always POUNDS in and out; the ladder decides which unit the
/// steps are counted in. See `Shown` for the display side.
public struct Stepper: Equatable, Sendable {
    public enum Ladder: Sendable { case pounds, kilos, plates }

    public static let lbPerKg = 2.20462262

    /// What the halving belongs to: an exercise and a set. A new key starts
    /// back at the full step.
    public private(set) var key: String?
    public private(set) var lastUp: Bool?
    public private(set) var scale: Double = 1

    public init() {}

    /// Back to the full step, with no direction remembered.
    public mutating func reset() {
        lastUp = nil
        scale = 1
    }

    /// One press. GOING BACK HALVES THE STEP: plus then minus means "smaller
    /// than that", and each reversal halves again, down to a quarter.
    public mutating func press(up: Bool, from lb: Double, ladder: Ladder, key: String,
                               floor: Double = 0) -> Double {
        if key != self.key {
            self.key = key
            reset()
        }
        if let lastUp, lastUp != up { scale = max(0.25, scale / 2) }
        lastUp = up
        return Stepper.next(from: lb, ladder: ladder, up: up, scale: scale, floor: floor)
    }

    /// The unit flipped: snap to the new ladder AND start its steps over.
    public mutating func flip(_ lb: Double, to ladder: Ladder) -> Double {
        reset()
        return Stepper.snapped(lb, ladder: ladder)
    }

    // MARK: - The ladders

    /// Kilos to the nearest 0.05: finer than any plate, coarse enough that
    /// 135lb reads 61.25 rather than 61.234986.
    public static func kg(_ lb: Double) -> Double { (lb / lbPerKg * 20).rounded() / 20 }

    /// Pounds from kilos, rounded so equal kilos always store equal pounds.
    public static func lb(fromKg kg: Double) -> Double { (kg * lbPerKg * 10_000).rounded() / 10_000 }

    /// 5lb, or 2.5lb at 20lb and under. 2.5kg, or 1.25kg under 9kg (the 20lb line).
    static func step(_ value: Double, ladder: Ladder, up: Bool) -> Double {
        switch ladder {
        case .plates: return 1
        case .pounds: return (up ? value >= 20 : value > 20) ? 5 : 2.5
        case .kilos: return (up ? value >= 9 : value > 9) ? 2.5 : 1.25
        }
    }

    /// The next point ON THE GRID in that direction. On the grid that is one
    /// step; off it (135lb shown as 61.25kg) it is the nearest grid point
    /// past it, 62.5 - adding a step to an odd number keeps it odd forever.
    /// The grid is the step times the halving scale, so a half step walks the
    /// half grid.
    ///
    /// BELOW ZERO when `floor` allows it (2026-10-11): an ASSISTED bodyweight
    /// lift, where the machine takes weight off him, is negative added weight.
    /// The ladder is mirrored there - its steps go by the size of the number,
    /// so -20 to -25 is a 5 like 20 to 25 is.
    public static func next(from lb: Double, ladder: Ladder, up: Bool, scale: Double = 1,
                            floor: Double = 0) -> Double {
        let now = ladder == .kilos ? lb / lbPerKg : lb
        // Away from zero is "up" for the ladder's size rule.
        let away = lb < 0 ? !up : up
        let grid = Stepper.step(abs(ladder == .kilos ? kg(lb) : lb), ladder: ladder, up: away) * scale
        let at = now / grid
        let near = at.rounded()
        // Within a hair of a grid point counts as on it: stored kilos carry
        // a 4-decimal rounding.
        let base = abs(at - near) < 1e-3 ? near : (up ? at.rounded(.down) : at.rounded(.up))
        let raw = (base + (up ? 1 : -1)) * grid
        let target = ladder == .kilos
            ? max(floor / lbPerKg, raw) : max(floor, raw)
        return ladder == .kilos ? Stepper.lb(fromKg: target) : target
    }

    /// The nearest whole step of a ladder: 145lb -> 65kg, 143.3lb -> 145lb.
    public static func snapped(_ lb: Double, ladder: Ladder) -> Double {
        switch ladder {
        case .plates: return lb
        case .kilos:
            // The EXACT kilos, not the 0.05-rounded ones: 135lb is 61.23kg,
            // nearer 60, but rounded first it is 61.25 - dead centre, and it
            // went to 62.5. The test caught it.
            let k = lb / lbPerKg
            let step = k < 9 ? 1.25 : 2.5
            return Stepper.lb(fromKg: (k / step).rounded() * step)
        case .pounds:
            let step = lb < 20 ? 2.5 : 5
            return (lb / step).rounded() * step
        }
    }

    // MARK: - Plate maths (2026-10-11)

    /// THE PLATES ON EACH SIDE of a bar for a total, heaviest first (his ask:
    /// tap the weight to see `45 + 25 + 2.5` a side). Greedy over the plates a
    /// gym has, which is exact for every weight on the stepper's grid. Nil when
    /// the total is under the bar, or the leftover cannot be made - a weight
    /// off the plate grid, shown as kilos.
    public static func plates(total: Double, kg: Bool) -> (bar: Double, side: [Double])? {
        let bar: Double = kg ? 20 : 45
        let set: [Double] = kg ? [25, 20, 15, 10, 5, 2.5, 1.25] : [45, 35, 25, 10, 5, 2.5]
        var left = (total - bar) / 2
        guard left >= -1e-6 else { return nil }
        var side: [Double] = []
        for plate in set {
            while left >= plate - 1e-6 {
                side.append(plate)
                left -= plate
            }
        }
        return abs(left) < 1e-6 ? (bar, side) : nil
    }

}
