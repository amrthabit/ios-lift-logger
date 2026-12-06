import Foundation

/// "AT LEAST N REPS" AND THE BATTERY, for the set he is about to do.
///
/// Both are readings of the log, worked out at draw time and stored nowhere
/// (INVARIANTS 6). The maths is `Reach` and `Estimate`; this only says which
/// sets they read: this exercise at THIS gym for the max (INVARIANTS 9), and the
/// open session for the tank.
public extension Store {
    struct ReachReading: Sendable {
        /// Nil when there is no max yet, or the weight is at or past it.
        public let atLeast: Int?
        /// `atLeast` before the floor, for the battery's level.
        public let repsLeft: Double?
        /// Nil before the first set of the day: a full tank is not news.
        public let battery: Reach.Battery?
        /// Seconds until the battery reaches its notch; zero once it has.
        public let readyIn: Double
        /// The estimate N is worked from: the lift's e1RM as the MCP reports
        /// it. Nil with no history at this gym.
        public let max: Double?
        /// The max right now, after today's fatigue: ec1rm. Nil with no fatigue.
        public let current: Double?
        /// The weight on the body, pounds: the bar, or his share of himself.
        public let load: Double
        /// What the set would move at N reps, pounds. Nil without an N, and for
        /// bodyweight, where "volume" would be mostly him.
        public let volume: Double?
    }

    func reach(_ config: SetConfig, at now: Date) -> ReachReading? {
        let machine = config.exercise.machine
        let load: Double
        switch config.unit {
        case .platesPerSide:
            // The sled's own weight is unknown, so there is no load to read.
            return nil
        case .bodyweight:
            guard let share = Estimate.bodyShare[machine] else { return nil }
            load = (openSession?.bodyweight ?? Estimate.bodyweightDefault) * share + config.weight
        case .lb:
            load = config.weight
        }

        // THIS GYM ONLY (INVARIANTS 9) - EXCEPT BODYWEIGHT (2026-10-11). Machines
        // differ between gyms, so a weighted lift reads only its own gym. The
        // load in a bodyweight lift is HIM, the same at every gym, so it reads
        // its history from all of them: dips at a new gym have the same reps in
        // them as dips at the old one. Found when the tour's new gym left every
        // bodyweight battery on the bare tank.
        let here = config.unit == .bodyweight
            ? liveSessions
            : liveSessions.filter { $0.gym == config.exercise.gym }
        let max = Estimate.estimate(of: machine, sessions: here, sets: doc.sets, now: now)

        var fatigue = 0.0, warm = 0.0
        var battery: Reach.Battery?
        var readyIn = 0.0
        if let open = openSession {
            let tanks = Estimate.tanks(for: machine, session: open, sets: doc.sets, now: now)
            fatigue = tanks.fast + tanks.slow
            let today = doc.sets
                .filter { $0.sessionId == open.id && $0.exercise == config.exercise }
                .sorted { $0.seq < $1.seq }
                .map { (weight: $0.unit == .lb ? $0.weight : load, reps: $0.reps) }
            warm = Reach.warmth(rampLoad: Reach.rampLoad(today))
            if tanks.fast + tanks.slow > 0 {
                battery = Reach.battery(fast: tanks.fast, slow: tanks.slow)
                readyIn = Reach.secondsToReady(fast: tanks.fast, slow: tanks.slow)
            }
        }
        let repsLeft = max.flatMap {
            Reach.repsLeft(weight: load, max: $0, fatigue: fatigue, warm: warm)
        }
        let atLeast = repsLeft.map { Swift.max(1, Int($0.rounded(.down))) }
        guard atLeast != nil || battery != nil || max != nil else { return nil }
        let volume = config.unit == .lb ? atLeast.map { Double($0) * load } : nil
        return ReachReading(atLeast: atLeast, repsLeft: repsLeft, battery: battery, readyIn: readyIn,
                            max: max, current: fatigue > 0.005 ? max.map { Reach.currentMax(max: $0, fatigue: fatigue) } : nil,
                            load: load, volume: volume)
    }
}

// MARK: - When the battery reaches the target (2026-10-11)

public extension Store {
    /// The target reps saved for an exercise (the battery's popover), before
    /// any clamp.
    static func storedTarget(_ machine: String) -> Int {
        let map = (try? JSONDecoder().decode([String: Int].self,
                    from: Data((UserDefaults.standard.string(forKey: "targetReps") ?? "{}").utf8))) ?? [:]
        return map[machine] ?? 8
    }

    /// The target in force: the saved one, clamped to what five more minutes
    /// of rest can reach (the battery's rule).
    func targetReps(_ config: SetConfig, at now: Date = Date()) -> Int {
        let want = Store.storedTarget(config.exercise.machine)
        guard let cap = reach(config, at: now.addingTimeInterval(300))?.atLeast else { return want }
        return max(1, min(want, cap))
    }

    /// THE MOMENT THE BATTERY REACHES THE TARGET, for the lock screen and the
    /// buzz (his ask, 2026-10-11), which cannot run the model themselves: the
    /// lock screen animates a bar between two dates, and a notification fires
    /// at one. Found by reading `reach` forward in five second steps, up to ten
    /// minutes. With no max to read, the tank's own notch time. Now, if it is
    /// already there; nil if it never gets there in ten minutes.
    func readyAt(_ config: SetConfig, now: Date = Date()) -> Date? {
        guard let reading = reach(config, at: now) else { return nil }
        if reading.atLeast == nil {
            return reading.battery == nil ? nil : now.addingTimeInterval(reading.readyIn)
        }
        let want = targetReps(config, at: now)
        for step in 0...120 {
            let t = now.addingTimeInterval(Double(step) * 5)
            if (reach(config, at: t)?.atLeast ?? 0) >= want { return t }
        }
        return nil
    }
}
