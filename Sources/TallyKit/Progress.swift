import Foundation

/// COMPARING A SET TO HISTORY, for the PR flash (GitHub #8). It also drove the
/// double progression flag (#9) until he removed that (#23): see SPEC.
///
/// Pure functions over sets, so the rules can be read without a Store.
public enum Progress {
    /// What a just-recorded set beat, if anything.
    public enum Record: Equatable, Sendable {
        /// More reps at this weight than ever before. Carries the old best.
        case reps(previous: Int)
        /// Heavier than this exercise has ever been lifted. Carries the old top.
        case weight(previous: Double)
    }

    /// Did `set` beat `history` (every earlier set of the SAME exercise)?
    ///
    /// NOTHING ON A FIRST TIME. A weight never lifted before is not a record
    /// of reps at it, and an exercise never done before has nothing to beat -
    /// calling either a PR would flash on every new machine.
    public static func record(_ set: LiftSet, against history: [LiftSet]) -> Record? {
        let earlier = history.filter { $0.id != set.id && $0.exercise == set.exercise }
        guard !earlier.isEmpty else { return nil }
        if set.unit != .bodyweight, let top = earlier.map(\.weight).max(), set.weight > top {
            return .weight(previous: top)
        }
        let atWeight = earlier.filter { $0.weight == set.weight }.map(\.reps)
        if let best = atWeight.max(), set.reps > best {
            return .reps(previous: best)
        }
        return nil
    }

}
