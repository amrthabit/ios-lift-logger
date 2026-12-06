import ActivityKit
import SwiftUI
import TallyKit
import WidgetKit

/// THE LOCK SCREEN SURFACE: A CLOCK, AND WHAT IT IS COUNTING - and, while
/// resting, how far into his usual rest he is and what the next set is
/// (GitHub #6, 2026-10-06). The next set earns its line where the old labels
/// did not: during a rest he is NOT standing at that machine yet.
///
/// The old version had nothing else. It carried the split, the exercise and a set count, and every
/// one of those is something he already knows while standing at the machine
/// that is in front of him - on a glanced-at surface they are noise around the
/// one number that is not knowable without looking.
///
/// NO BUTTONS: a button here needs an App Intent, and an intent built with
/// xtool on Linux carries no metadata for the system to resolve, so it would be
/// a control that silently does nothing. A surface that lies about what it can
/// do is worse than one that only reports.
///
/// THE CLOCK IS RENDERED BY THE SYSTEM, from a date, with
/// `Text(timerInterval:)`. That is the only kind of clock that stays correct on
/// a locked phone with the app not running - anything the app had to push would
/// be as stale as the last time it was awake.
@main
struct TallyWidgetBundle: WidgetBundle {
    var body: some Widget {
        TallyLiveActivity()
    }
}

struct TallyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TallyAttributes.self) { context in
            // CENTRED BY SPACERS ON BOTH SIDES, not by asking a stack to fill
            // the width - the activity hands its content a leading-aligned box
            // and a `frame(maxWidth:)` inside it centred the stack, not the
            // clock, so the number still sat off to the left.
            //
            // THE WORD IS BESIDE THE NUMBER, not under it, and big enough to
            // read at the same glance: they are one line, `1:24 rest`, not a
            // figure with a caption.
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Spacer(minLength: 0)
                    Clock(state: context.state, size: 46)
                    Caption(state: context.state, size: 20)
                    Spacer(minLength: 0)
                }
                // RESTING ONLY: how far into his usual rest, and what is next
                // (GitHub #6). During a set the clock is the whole story.
                Upcoming(state: context.state, size: 15)
                    .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // ONE REGION, THE CENTRE ONE. Filling leading and trailing with
                // labels is what makes an expanded island look like a form; the
                // island is the same fact as the lock screen at another size,
                // and that fact is one number.
                DynamicIslandExpandedRegion(.center) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Spacer(minLength: 0)
                        Clock(state: context.state, size: 34)
                        Caption(state: context.state, size: 16)
                        Spacer(minLength: 0)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Upcoming(state: context.state, size: 13)
                }
            } compactLeading: {
                // The word on the left, the number on the right, which is the
                // reading order of the sentence they make.
                Caption(state: context.state, size: 12)
                    .padding(.leading, 2)
            } compactTrailing: {
                Clock(state: context.state, size: 14)
                    // Compact regions are tight and a running clock grows as it
                    // crosses a ten, so it is given room for its widest moment
                    // rather than being allowed to push the island about.
                    .frame(width: 42, alignment: .trailing)
            } minimal: {
                Clock(state: context.state, size: 12)
                    .frame(width: 34)
            }
        }
    }
}

/// Counting up through a set, counting up through the rest after it.
///
/// GREEN WHILE LIFTING, the same green the app's elapsed clock uses, and plain
/// white while resting - so the lock screen and the screen in his hand never
/// say different things.
private struct Clock: View {
    let state: TallyAttributes.ContentState
    let size: CGFloat

    private var from: Date? {
        state.phase == .lifting ? state.setStartedAt : state.restSince
    }

    var body: some View {
        Group {
            if let from {
                Text(timerInterval: from...Date(timeIntervalSinceNow: 60 * 60 * 6),
                     pauseTime: nil, countsDown: false, showsHours: false)
            } else {
                Text("0:00")
            }
        }
        .font(.system(size: size, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(state.phase == .lifting ? S.live : .white)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// THE REST BAR AND THE NEXT SET, while resting.
///
/// The bar is `ProgressView(timerInterval:)`, rendered by the system from two
/// dates, for the same reason the clock is: it has to keep moving on a locked
/// phone with the app asleep. It fills toward his own median rest for the
/// exercise and simply sits full past it - this app reports rest, it does not
/// tell him to stop.
private struct Upcoming: View {
    let state: TallyAttributes.ContentState
    let size: CGFloat

    var body: some View {
        if state.phase == .resting {
            VStack(spacing: 4) {
                // THE BATTERY (his ask, 2026-10-11): it fills from the end of
                // the set to the moment the app worked out the battery reaches
                // the target, amber, with that moment counting down beside the
                // target reps; green if it was already there when last told.
                // The system draws both from dates, so they move on a locked
                // phone. Without a reading, the old bar toward his usual rest.
                if let since = state.restSince, let ready = state.readyAt, ready > since {
                    let done = ready <= Date()
                    HStack(spacing: 10) {
                        ProgressView(timerInterval: since...ready, countsDown: false,
                                     label: { EmptyView() }, currentValueLabel: { EmptyView() })
                            .tint(done ? S.live : S.amber)
                        if let reps = state.targetReps {
                            Text("\(reps) reps")
                                .font(.system(size: size, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        if !done {
                            Text(timerInterval: Date()...ready, countsDown: true, showsHours: false)
                                .font(.system(size: size, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(S.amber)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                } else if let since = state.restSince, let target = state.restTarget, target > 0 {
                    ProgressView(timerInterval: since...since.addingTimeInterval(Double(target)),
                                 countsDown: false, label: { EmptyView() },
                                 currentValueLabel: { EmptyView() })
                        .tint(.white)
                }
                if let next = state.next {
                    Text("next  \(next)")
                        .font(.system(size: size, weight: .semibold))
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }
}

/// One word for which of the two things the clock is counting. Without it a
/// number on a lock screen is just a number.
private struct Caption: View {
    let state: TallyAttributes.ContentState
    let size: CGFloat

    var body: some View {
        Text(state.phase == .lifting ? "set" : "rest")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.gray)
            .lineLimit(1)
    }
}
