import SwiftUI
import TallyKit

/// ONE DAY, AS MUCH SCREEN AS IT NEEDS, FOR A SCREENSHOT.
///
/// His reason was specific: a long day does not fit a card, and a screenshot of
/// half of one is not a record of anything. Holding a day lifts it out of the
/// list and gives it room to be long in.
///
/// AS MUCH ROOM AS IT NEEDS, NOT ALL OF IT. The card CAN reach the edges of the
/// screen and should not when the day does not go that far - a two exercise day
/// pinned to full height is a mostly empty rectangle. It sizes to the day,
/// centres while it fits, and scrolls once it does not.
///
/// IT IS THE SAME CARD, PICKED UP. Same header, same bands, same tint, same
/// corner as the one in the list. Holding a day should feel like the card was
/// lifted rather than like a different screen was opened about it, so the only
/// things that change are how much room it has and what is behind it.
///
/// EVERYTHING ELSE GOES BEHIND A HEAVY BLUR. SPEC says no materials and no
/// blurs, and this is the third deliberate exception to the bare rules, after
/// the rest pill's radius and the day cards'. It earns it the same way: the
/// blur is not decoration, it is the thing that makes the screenshot clean.
/// Without it the list shows through at the edges of the frame and the picture
/// is of an app rather than of a day.
///
/// NO CHROME, so A TAP ANYWHERE PUTS IT DOWN. No title bar, no close button, no
/// page furniture - anything added here ends up in the photograph - and with
/// nothing in it to press, every tap can mean the one thing.
struct Spotlight: View {
    @EnvironmentObject private var store: Store
    let day: Session
    let close: () -> Void

    private var lines: [DayLine] { store.breakdown(of: day) }

    var body: some View {
        GeometryReader { screen in
            ScrollView {
                card
                    .padding(S.gap)
                    // CENTRED WHEN IT FITS, SCROLLING WHEN IT DOES NOT. The
                    // card used to be pinned to the full height of the screen,
                    // so a two exercise day was a mostly empty rectangle. It
                    // sizes to the day now and only reaches the edges when the
                    // day actually goes that far.
                    .frame(minHeight: screen.size.height, alignment: .center)
            }
            .scrollIndicators(.hidden)
        }
        .background(
            // The scrim over the blurred app behind. Blur alone leaves bright
            // shapes that still read as content.
            Color.black.opacity(0.45).ignoresSafeArea()
        )
        // A TAP ANYWHERE PUTS IT DOWN, including on the day itself. There is
        // nothing to press in here - no chrome, by design - so every tap can
        // mean the one thing. Dragging still scrolls a long day, because a tap
        // recogniser gives up the moment the finger travels.
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }

    /// EXACTLY THE CARD FROM THE LIST, opened. Same header, same bands, same
    /// tint, same corner. Holding a day should feel like the card was picked up
    /// rather than like a different screen was opened about it - so the only
    /// things that change are how much room it has and what is behind it.
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, S.gap)
                .padding(.top, 10)
                .padding(.bottom, 8)

            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                ExerciseRow(line: line)
                    .padding(.horizontal, S.gap)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(stripe(index))
            }
            if lines.isEmpty {
                Text("no sets recorded")
                    .font(S.font(size: S.small))
                    .foregroundStyle(S.dim)
                    .padding(S.gap)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Black underneath the card's own tint, because the tint is translucent
        // and the blurred list behind would otherwise come through the day -
        // which is the one thing the blur exists to prevent.
        //
        // ONE BACKGROUND WITH AN OVERLAY, not two backgrounds. Each `.background`
        // goes BEHIND the last, so stacking them painted the black over the tint
        // and the card came out flat black - the same day in a different colour
        // depending on how it was opened.
        .background(
            RoundedRectangle(cornerRadius: S.corner)
                .fill(S.bg)
                .overlay(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.09)))
        )
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }

    /// The same facts the card's header carries, in the same order. A
    /// screenshot has to say which day it is without anything around it.
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(day.split.rawValue)
                    .font(S.font(size: S.small, weight: .semibold))
                Text(stamp)
                    .font(S.font(size: S.small))
                    .monospacedDigit()
                    .foregroundStyle(S.dim)
                if let minutes = day.summary?.minutes {
                    Text("\(minutes)m")
                        .font(S.font(size: S.small))
                        .monospacedDigit()
                        .foregroundStyle(S.dim)
                }
                Spacer()
                Text("\(lines.reduce(0) { $0 + $1.sets.count }) sets")
                    .font(S.font(size: S.small))
                    .monospacedDigit()
                    .foregroundStyle(S.dim)
            }
            HStack(spacing: 8) {
                if let gap = store.doc.gapDays(before: day) {
                    Text("\(gap)d since \(day.split.rawValue)")
                }
                if day.gym != store.usualGym {
                    Text(store.gymName(day.gym).uppercased())
                }
            }
            .font(S.font(size: S.small))
            .foregroundStyle(S.rule)
        }
        .foregroundStyle(S.fg)
    }

    private var stamp: String {
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd"
        let time = DateFormatter()
        time.dateFormat = "HH:mm"
        return "\(date.string(from: day.startTs))   \(time.string(from: day.startTs))"
    }
}
