import Foundation

/// THE FIRST RUN'S DAY (his ask, 2026-10-11): "make the default days easy and
/// start with non-bodyweight exercises so it's easier to onboard".
public extension Store {
    /// A short day for a first session: the weighted exercises first - the
    /// stepper and the battery read plainest on a plate or a dumbbell - then
    /// bodyweight, and only the first `keep` of them switched on. The rest stay
    /// in the list, switched off, one tap from back. Idle only.
    func easeFirstDay(keep: Int = 4) {
        guard case .idle(let split, let plan) = state else { return }
        let on = plan.filter(\.included)
        let ordered = on.filter { $0.config.unit != .bodyweight }
            + on.filter { $0.config.unit == .bodyweight }
        let day = ordered.enumerated().map { index, item in
            PlanItem(config: item.config, included: index < keep)
        }
        state = .idle(split, plan: Store.settle(day + plan.filter { !$0.included }))
    }
}
