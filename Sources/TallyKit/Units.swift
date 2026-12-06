import Foundation

/// POUNDS ARE STORED; KILOGRAMS ARE SHOWN. Added 2026-10-07 for the release.
///
/// His design: "lb will be whats stored and the front end just converts, per
/// exercise user can switch kg or pounds by tapping the weight text". So no
/// record, no merge rule and no MCP read changes: a set at 61.25kg is written
/// as 135.03lb, and only what is DRAWN depends on this.
///
/// PER EXERCISE, on the phone: a gym's dumbbells can be in pounds and its
/// plates in kilos, and the choice is about how a number reads, not what it is.
///
/// IN KG THE LADDER IS KG. Steps of 2.5kg, 1.25kg under 9kg (the 20lb line of
/// the pound ladder), and the stored pounds are always computed from a ROUNDED
/// kilo value, so the same kilo weight is the same stored number every time.
/// Adding 5.51lb to a running total would drift, and the reps x weight grid
/// would split one weight into two cells.
public enum Shown {
    public static let lbPerKg = Stepper.lbPerKg
    nonisolated static let key = "units.kg"

    public static func inKg(_ machine: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(machine)
    }

    static func setKg(_ on: Bool, for machine: String) {
        var all = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        if on { all.insert(machine) } else { all.remove(machine) }
        UserDefaults.standard.set(Array(all).sorted(), forKey: key)
    }

    /// Kilos to the nearest 0.05, which is finer than any plate and coarse
    /// enough that 135lb reads 61.25 rather than 61.234986.
    static func kg(_ lb: Double) -> Double { Stepper.kg(lb) }

    /// Pounds from a kilo value, rounded so equal kilos store equal pounds.
    static func lb(fromKg kg: Double) -> Double { Stepper.lb(fromKg: kg) }

    /// The number for a pounds weight, in whichever unit this exercise shows.
    public static func number(_ lb: Double, machine: String) -> String {
        inKg(machine) ? weightText(kg(lb)) : weightText(lb)
    }

    /// `number`, with quarters as one glyph: the giant weight on READY.
    public static func compact(_ lb: Double, machine: String) -> String {
        compactWeightText(inKg(machine) ? kg(lb) : lb)
    }

    public static func suffix(_ machine: String) -> String { inKg(machine) ? "kg" : "lb" }

    /// Which ladder a weight steps on, from its unit and this exercise's choice.
    public static func ladder(unit: Unit, machine: String) -> Stepper.Ladder {
        switch unit {
        case .platesPerSide: return .plates
        case .lb, .bodyweight: return inKg(machine) ? .kilos : .pounds
        }
    }

    /// One press of a weight stepper: the next weight, in pounds.
    ///
    /// `scale` is the session stepper's halving (see `nudge` in ContentView):
    /// 1 normally, a half or a quarter once he has gone up then back down.
    public static func next(from weight: Double, unit: Unit, machine: String,
                            up: Bool, scale: Double = 1) -> Double {
        Stepper.next(from: weight, ladder: ladder(unit: unit, machine: machine), up: up, scale: scale)
    }
}

extension Store {
    /// Flip one exercise between pounds and kilos. Display only.
    public func toggleKg(_ machine: String) {
        Shown.setKg(!Shown.inKg(machine), for: machine)
        objectWillChange.send()
        mirror()
    }
}
