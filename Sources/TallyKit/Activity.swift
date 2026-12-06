import ActivityKit
import Foundation

/// THE LOCK SCREEN, BACK, AND ONLY THE HALF THAT EVER WORKED.
///
/// A Live Activity was built once and removed on 2026-09-08 because its BUTTONS
/// could not work: App Intents need `appintentsmetadataprocessor`, a macOS-only
/// tool that SwiftPM does not run, so a build made with xtool on Linux ships no
/// intent metadata and a tap resolves to nothing, silently. That wall has not
/// moved.
///
/// The DISPLAY half never had that problem, and it is the half he asked for:
/// "just shows the timer". So this activity has no controls at all. It is a
/// clock, an exercise name and a set count, and everything on it is rendered by
/// the system from a date - which is the only way a countdown can be right on a
/// phone that is asleep with the app not running.
///
/// IT READS NOTHING. Every value comes from the ContentState the app pushes, so
/// there is no App Group, no shared file, and no way for the two processes to
/// disagree: the widget has no independent source of truth to get out of step
/// with.
public struct TallyAttributes: ActivityAttributes {
    /// The part that changes.
    public struct ContentState: Codable, Hashable, Sendable {
        /// Which clock to draw, and which way it runs.
        public var phase: Phase
        /// The set in progress started here. Counts UP from it.
        public var setStartedAt: Date?
        /// The rest started here. Also counts up - this app does not tell him
        /// when to stop resting, it tells him how long he has been.
        public var restSince: Date?
        public var exercise: String
        public var setsDone: Int
        /// THE SET AFTER THIS REST, as one line: `incline barbell 145x8`
        /// (GitHub #6). Optional so a state pushed by an older build still
        /// decodes.
        public var next: String?
        /// His measured rest for this exercise, in seconds - the same target
        /// the app colours rest against. Drawn as a bar that fills toward it.
        public var restTarget: Int?
        /// THE BATTERY (2026-10-11): when it reaches the target, and the
        /// target. The lock screen fills a bar from `restSince` to `readyAt`
        /// and counts down to it; nil when there is nothing to read.
        public var readyAt: Date?
        public var targetReps: Int?

        public init(phase: Phase, setStartedAt: Date? = nil, restSince: Date? = nil,
                    exercise: String, setsDone: Int, next: String? = nil,
                    restTarget: Int? = nil, readyAt: Date? = nil, targetReps: Int? = nil) {
            self.phase = phase
            self.setStartedAt = setStartedAt
            self.restSince = restSince
            self.exercise = exercise
            self.setsDone = setsDone
            self.next = next
            self.restTarget = restTarget
            self.readyAt = readyAt
            self.targetReps = targetReps
        }
    }

    /// Fixed for the life of the session.
    public var sessionId: String
    public var split: String

    public init(sessionId: String, split: String) {
        self.sessionId = sessionId
        self.split = split
    }
}

/// What the surface is showing. NOT the machine: `count` and `feel` are two
/// questions asked of him while the same rest runs, and the lock screen has no
/// way to answer either, so to it they are one thing - resting.
public enum Phase: String, Codable, Hashable, Sendable {
    case lifting
    case resting
}

/// Starting, updating and ending the one activity.
///
/// Every call is a no-op when Live Activities are unavailable or switched off,
/// so the app keeps working with the surface simply absent rather than throwing
/// on a phone where he turned them off.
@available(iOS 26.0, *)
public enum Live {
    public static var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    public static var current: Activity<TallyAttributes>? {
        Activity<TallyAttributes>.activities.first
    }

    public static func start(_ attributes: TallyAttributes,
                             _ state: TallyAttributes.ContentState) {
        guard isAvailable, current == nil else { return }
        _ = try? Activity.request(attributes: attributes,
                                  content: .init(state: state, staleDate: nil))
    }

    /// Push a new state into the EXISTING activity. This is the whole point: the
    /// surface changes in place, nothing new is delivered, nothing makes a
    /// sound. The first build of this feature posted a notification per
    /// transition and banner-ed over itself while he was using the app.
    public static func update(_ state: TallyAttributes.ContentState) async {
        guard let activity = current else { return }
        await activity.update(.init(state: state, staleDate: nil))
    }

    public static func end() async {
        for activity in Activity<TallyAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
