import SwiftUI

/// The bare style. There is deliberately almost nothing here.
///
/// The owner asked to see what a bare app looks like, so every SwiftUI default
/// that adds decoration is removed rather than restyled:
///
/// - NO rounded corners. Every surface is a `Rectangle`. Not a small radius, not
///   a "subtle" one - zero, so the shape is a decision he can look at and then
///   change on purpose.
/// - NO default button chrome. `.buttonStyle(.plain)` everywhere, because
///   SwiftUI's default gives a tinted label with its own padding and press
///   animation, none of which was chosen.
/// - NO materials, blurs, shadows or gradients.
/// - NO NavigationStack. It brings a bar, a title, and safe area insets that are
///   not free.
/// - ONE font, the system font, at two sizes. Hierarchy comes from size and
///   weight only.
///
/// Everything below is a token, so "make it less stark" is a change to this file
/// and not a sweep through the screens.
public enum S {
    /// Pure black and pure white. Not `Color(.systemBackground)`, which is a
    /// near-black that carries Apple's opinion about elevation.
    public static var bg: Color { Tokens.shared.color("bg", .black) }
    public static var fg: Color { Tokens.shared.color("fg", .white) }

    /// The one non-monochrome value, used only where a state must be readable at
    /// a glance from across a gym. Nothing decorative is ever coloured.
    public static var live: Color { Tokens.shared.color("live", Color(red: 95 / 255, green: 217 / 255, blue: 122 / 255)) }

    /// Text ON the live colour, for the one button that is filled with it.
    public static var onLive: Color { Tokens.shared.color("onLive", Color(red: 6 / 255, green: 37 / 255, blue: 15 / 255)) }

    /// The second, and the only other one there will be. It marks the controls
    /// that THROW WORK AWAY, and nothing else - `discard session` today.
    ///
    /// A destructive control that looks like every other button is the one place
    /// this app's flatness would actually cost him something, because every
    /// surface here is the same rectangle and there is otherwise nothing to make
    /// the hand hesitate. Colour is doing a job here rather than decorating.
    /// THE BATTERY WHILE IT CHARGES, below the notch: iOS's amber.
    public static var amber: Color { Tokens.shared.color("amber", Color(red: 1.0, green: 0.8, blue: 0.0)) }
    public static var danger: Color { Tokens.shared.color("danger", Color(red: 1.0, green: 0.23, blue: 0.19)) }

    /// Dimmed foreground for context lines. A grey, not an opacity on `fg`, so a
    /// stack of dimmed things cannot compound into invisibility.
    public static var dim: Color { Tokens.shared.color("dim", Color(white: 154 / 255)) }

    /// A hairline. One pixel at every scale, because a "border" that thickens
    /// with the device is a decoration.
    public static var rule: Color { Tokens.shared.color("rule", Color(white: 56 / 255)) }

    public static var big: CGFloat { Tokens.shared.number("big", 34) }
    public static var body: CGFloat { Tokens.shared.number("body", 18) }
    public static var small: CGFloat { Tokens.shared.number("small", 14) }

    /// THE STATE NAME, the largest word on a screen. It was `big`.
    public static var title: CGFloat { Tokens.shared.number("title", 56) }
    /// THE NUMBER BEING ACTED ON: the weight at READY. It was `big`.
    public static var hero: CGFloat { Tokens.shared.number("hero", 96) }

    /// CORNERS IN PROPORTION TO WHAT THEY ROUND (2026-10-11). One radius on
    /// everything made a 30 point pill nearly a capsule and a 100 point button
    /// look square, so the radius follows the height, roughly a quarter of it
    /// for small things and less as they grow:
    ///
    /// - `cornerPill`, 7: pills and chips, about 30 points tall
    /// - `cornerSmall`, 9: cells and editor rows, about 44
    /// - `corner`, 12: blocks and cards, which hold rows
    /// - `cornerButton`, 16: the big button, about 100
    ///
    /// The day strip is CONCENTRIC with the block that slides inside it: the
    /// block is a cell, inset 3, so the strip is a cell plus 3.
    public static var cornerPill: CGFloat { Tokens.shared.number("cornerPill", 7) }
    public static var cornerSmall: CGFloat { Tokens.shared.number("cornerSmall", 9) }
    public static var corner: CGFloat { Tokens.shared.number("corner", 12) }
    public static var cornerButton: CGFloat { Tokens.shared.number("cornerButton", 16) }
    public static var cornerStrip: CGFloat { cornerSmall + 3 }

    /// The vertical padding of a list row. It was 10; 8 reads tighter without
    /// the rows touching.
    public static var rowPad: CGFloat { Tokens.shared.number("rowPad", 8) }

    /// THE BIG BUTTON'S HEIGHT, fixed rather than padded, so the cell beside it
    /// (`more`, since 2026-10-11) can be exactly as tall.
    public static var buttonHeight: CGFloat { Tokens.shared.number("buttonHeight", 88) }

    /// One spacing unit. Multiples of this only, so nothing is nudged by eye.
    public static var gap: CGFloat { Tokens.shared.number("gap", 10) }

    /// THE ONE SCALE, green through grey to red, five steps.
    ///
    /// Feel uses it and so does rest, and they must be the same five colours or
    /// green would mean two different things one line apart. The middle is `dim`
    /// - the ordinary colour of every number in the app - because the expected
    /// answer should not catch the eye. That is what leaves the ends free to.
    ///
    /// Index 0 is EASIEST: too easy, or more rest than the target. Index 4 is
    /// hardest: failure, or almost no rest at all.
    public static var scale: [Color] { [
        live,
        // ONE GREEN IN THE APP (his ask, 2026-10-11: "make sure all greens
        // match"). This step was its own bluer green; it is now the live green,
        // fainter, so the scale still steps down without a second hue.
        live.opacity(0.6),                           // halfway to grey
        dim,
        Color(red: 0.78, green: 0.39, blue: 0.37),   // halfway to red
        danger,
    ] }
}

/// `3:00`. Seconds as a clock, in the one place that decides how.
public func clockText(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

/// `48` under a minute, `2:59` over it.
///
/// The leading `0:` is most of the width of a short pill and carries nothing: on
/// a row where a set is 24pt wide, two characters saying "less than a minute"
/// are two characters the number itself already said.
public func briefTime(_ seconds: Int) -> String {
    seconds < 60 ? "\(seconds)" : clockText(seconds)
}

/// FEEL, AS TALLY MARKS. The app's own icon, at thirteen points.
///
/// The words were fine and the marks are better: `medium` and `heavy` are the
/// same length and the same shape, so a column of them had to be READ, where
/// three strokes against four is a glance. It is also the mark the app is named
/// for and draws on its own home screen.
///
/// MORE MARKS MEANS HARDER, one to five. Failure lands on five, which is the
/// complete five bar gate - four uprights and the diagonal struck through them,
/// exactly as `tools/icon.py` draws it. That the hardest set is the finished
/// gate is a coincidence worth keeping.
///
/// The colour runs green to red through the ordinary foreground: `too easy` is
/// green because he left reps on the table, `medium` is the same grey as every
/// other number on the row because it is the expected answer and should not
/// catch the eye, and `failure` is the red used nowhere else but here and
/// `discard`.
public struct FeelMark: View {
    let feel: Feel
    /// CENTRED IN ITS OWN BOX, for the picker rather than the log.
    ///
    /// The uprights sit in fixed slots so that a three and a four line up down
    /// a column of sets - that is the whole reason they are not centred - but
    /// five of them side by side in a row of buttons is a different job, and
    /// there a one hanging off the left edge of its button just looks wrong.
    let centred: Bool
    /// AS WIDE AS ITS OWN MARKS, for a set pill (his ask, 2026-10-11: "don't
    /// make the tallies take unnecessary space"). The fixed four slots are for
    /// a column of sets, where a three and a four must line up; in a pill there
    /// is no column, so a one is one stroke wide.
    let tight: Bool

    public init(_ feel: Feel, centred: Bool = false, tight: Bool = false) {
        self.feel = feel
        self.centred = centred
        self.tight = tight
    }

    private var tightWidth: CGFloat {
        count == 5 ? FeelMark.width
            : FeelMark.gap * CGFloat(min(count, 4) - 1) + FeelMark.stroke
    }

    /// One to five. The scale is ordered, so this is just its position.
    private var count: Int {
        (Feel.allCases.firstIndex(of: feel) ?? 2) + 1
    }

    /// The scale is ordered easiest first, and so is `S.scale`.
    private var colour: Color { S.scale[min(count - 1, S.scale.count - 1)] }

    /// PROPORTIONS TAKEN FROM `tools/icon.py`, which draws the app icon.
    ///
    /// There `STROKE = SIZE/16` and the four uprights span half the canvas, so
    /// the gap between them is `SIZE/6` - a gap to stroke ratio of exactly 8:3.
    /// This was running near 5:1, which read as four separate lines rather than
    /// one mark.
    ///
    /// The HEIGHT is the deliberate exception. The icon's is 16:3 against its
    /// stroke, which at this size would be a mark too short to sit level with
    /// the numbers beside it. A tally in a row of text has a job the icon does
    /// not, so it keeps the text's height and takes the icon's rhythm.
    static let stroke: CGFloat = 1.6
    static let gap = stroke * 8 / 3
    /// The strike over-runs the uprights at both ends and a `Canvas` clips, so
    /// the width carries that overhang on each side.
    static let over = stroke * 1.5
    public static var width: CGFloat { gap * 3 + (over + stroke / 2) * 2 }

    public var body: some View {
        Canvas { context, size in
            let stroke = FeelMark.stroke
            let span = FeelMark.gap * 3
            // What this mark actually occupies, which is the full span only at
            // four and five.
            let used = FeelMark.gap * CGFloat(min(count, 4) - 1)
            let left = tight && count < 5 ? stroke / 2
                : FeelMark.over + stroke / 2 + (centred ? (span - used) / 2 : 0)
            let top = stroke / 2
            let bottom = size.height - stroke / 2

            var marks = Path()
            // Four upright slots, always in the same places, so a three and a
            // four line up rather than being centred against each other.
            for index in 0..<min(count, 4) {
                let x = left + FeelMark.gap * CGFloat(index)
                marks.move(to: CGPoint(x: x, y: top))
                marks.addLine(to: CGPoint(x: x, y: bottom))
            }
            if count == 5 {
                // Struck through, low left to high right, crossing the uprights
                // rather than meeting them. Same as the icon.
                marks.move(to: CGPoint(x: left - FeelMark.over, y: bottom - stroke))
                marks.addLine(to: CGPoint(x: left + span + FeelMark.over, y: top + stroke))
            }
            context.stroke(marks, with: .color(colour),
                           style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
        }
        .frame(width: tight ? tightWidth : FeelMark.width, height: 11)
        .accessibilityLabel(feel.rawValue)
    }
}

/// TIME, AS A PILL THE LENGTH OF ITSELF.
///
/// The unit of a day read back. A set and the rest after it are both just
/// durations, so both are the same object and **one second is the same width in
/// both** - that is what makes a row of them a time axis rather than a row of
/// badges. Rest genuinely dwarfs work, and the shape says so before any number
/// is read.
///
/// The time sits INSIDE the pill and whatever the pill is ABOUT sits under it.
/// The pill answers "how long, compared to the others" and the caption answers
/// "of what".
///
/// Rest is CONTEXT, NOT A METRIC. SPEC is explicit that no progression
/// conclusion is drawn from it, and none is here: this is a shape to notice.
public struct TimePill: View {
    /// NIL IS NOT ZERO. Every backfilled set has no duration - the health log
    /// never recorded one - and drawing `0:00` would claim the set took no time
    /// rather than that nobody timed it. Those draw at the minimum width with a
    /// dash, which puts them on the row without lying about where.
    let seconds: Int?
    let colour: Color
    /// What the pill is about - a set, as `95x13`. Rest pills have none: the
    /// gap is not about anything.
    let caption: String?

    public init(seconds: Int?, colour: Color, caption: String? = nil) {
        self.seconds = seconds
        self.colour = colour
        self.caption = caption
    }

    /// ONE SCALE FOR EVERY DURATION.
    ///
    /// Tightened from 0.8 once the row was real: at 0.5 a three minute rest is
    /// 90pt and a whole squat exercise - three sets and the rests between them -
    /// fits one line instead of wrapping to two. A wrapped row stops being an
    /// axis, because the second line restarts at the left and reads as a fresh
    /// beginning rather than a continuation.
    public static let perSecond: CGFloat = 0.5
    /// Floor and ceiling. A 20 second set still has to hold `0:20`, and a five
    /// minute rest must not run off the screen and stop being comparable.
    /// The floor is the one place proportionality is given up, and it is given
    /// up for legibility rather than taste.
    static let minWidth: CGFloat = 24
    static let maxWidth: CGFloat = 160
    static var height: CGFloat { S.small + 2 }

    private var width: CGFloat {
        guard let seconds else { return TimePill.minWidth }
        return min(max(CGFloat(seconds) * TimePill.perSecond, TimePill.minWidth), TimePill.maxWidth)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(seconds.map(briefTime) ?? "-")
                .font(S.font(size: S.small))
                .monospacedDigit()
                .foregroundStyle(colour)
                .frame(width: width, height: TimePill.height)
                // THE ONE ROUNDED THING IN THE APP, and a deliberate exception
                // to the zero radius rule - see SPEC. No border: at this height
                // an outline and a fill are two lines saying one thing, and the
                // outline wins the eye from the length, which is the point.
                .background(
                    RoundedRectangle(cornerRadius: TimePill.height / 2)
                        .fill(colour.opacity(0.22))
                )
            if let caption {
                // THE CAPTION DOES NOT WIDEN THE PILL. `135x10` is wider than
                // the pill above it, and letting that set the item's width
                // pushed the next pill along by the length of a label rather
                // than by the length of a duration - which breaks the axis, the
                // one thing this row is for. `fixedSize` keeps the text at its
                // natural width and the outer frame reports the pill's, so the
                // label simply runs on underneath the gap that follows.
                Text(caption)
                    .font(S.font(size: S.small))
                    .monospacedDigit()
                    .foregroundStyle(S.dim)
                    .fixedSize()
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

public extension S {
    /// Rest against the target for THAT EXERCISE, on the shared scale.
    ///
    /// The target was a flat 180 baked in here. It is `Store.restTarget` now -
    /// the median rest he actually takes on the exercise - because a fixed
    /// number called two thirds of his accessory work "barely rested". The
    /// ratios below did not change: what a rest is compared TO did.
    static func restColour(_ seconds: Int, target: Int = Store.restFallback) -> Color {
        let target = target > 0 ? Double(target) : Double(Store.restFallback)
        switch Double(seconds) / target {
        case 1.5...: return scale[0]          // far more rest than planned
        case 1.15..<1.5: return scale[1]
        case 0.85..<1.15: return scale[2]     // on target, and so: unremarkable
        case 0.5..<0.85: return scale[3]
        default: return scale[4]              // barely rested
        }
    }

    /// Feel, on the same five. The tallies are gone from the recent screen but
    /// the colour is not: it moved onto the set's own pill, which is the only
    /// thing that set still draws.
    static func feelColour(_ feel: Feel) -> Color {
        scale[min(Feel.allCases.firstIndex(of: feel) ?? 2, scale.count - 1)]
    }
}

/// A WRAPPING ROW. Items left to right, next line when the edge is reached.
///
/// `HStack` cannot wrap and a `Grid` would force columns, which is exactly wrong
/// here: these pills are deliberately different widths and a grid would throw
/// that away. So it is a `Layout`, which is about thirty lines and does the one
/// thing needed.
public struct Flow: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 6

    public init(spacing: CGFloat = 5, lineSpacing: CGFloat = 6) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
    }

    private func walk(_ subviews: Subviews, width: CGFloat,
                      place: ((LayoutSubview, CGPoint, CGSize) -> Void)? = nil) -> CGSize {
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            place?(view, CGPoint(x: x, y: y), size)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: width, height: y + lineHeight)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                             cache: inout ()) -> CGSize {
        walk(subviews, width: proposal.width ?? .infinity)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                              subviews: Subviews, cache: inout ()) {
        _ = walk(subviews, width: bounds.width) { view, point, size in
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                       proposal: ProposedViewSize(size))
        }
    }
}

/// THE BUTTON AT THE BOTTOM OF A SCREEN. There is one per screen and it is the
/// thing the screen is for: `start` on idle, `back` on the recent list.
///
/// A THUMB TARGET, NOT A LINK. These sit at the bottom of screens he reaches
/// one-handed between sets, so the padding is three units rather than one - it
/// was a text-height strip, the smallest thing on a screen made of large soft
/// cards.
///
/// Rounded to the same 6pt as the day cards, with no border: it is the last
/// surface in the same stack, and a square one among rounded ones reads as
/// belonging to a different screen.
///
/// ONE COMPONENT so the two cannot drift. `start` and `back` were written out
/// separately and were already two different sizes and two different shapes by
/// the time anyone looked at them together. It replaces `SquareButton` and
/// `SquareChoice`, which nothing had used for a long time.
public struct BigButton: View {
    let title: String
    /// An SF Symbol beside the word. The button is pressed standing up, often
    /// without looking straight at it, and a shape is quicker to find than a
    /// word - but the word stays, because a shape alone is a guess.
    let icon: String?
    /// Half height. For a button that leads SOMEWHERE ELSE rather than doing the
    /// thing the screen is for - `recent` on the idle screen sits above `start`
    /// and must not compete with it, but it is the same object and should not be
    /// a different one.
    let compact: Bool
    /// FILLED WITH THE LIVE COLOUR: the one button that starts something
    /// (`start`, `start set`). Green on a screen means go, and only one thing
    /// on a screen is go.
    let primary: Bool
    let action: () -> Void

    public init(_ title: String, icon: String? = nil, compact: Bool = false,
                primary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.compact = compact
        self.primary = primary
        self.action = action
    }

    private var size: CGFloat {
        compact ? S.body : Tokens.shared.number("button", 24)
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(S.font(size: size, weight: .bold))
                }
                Text(title).font(S.font(size: size, weight: primary ? .black : .bold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? nil : S.buttonHeight)
            .padding(.vertical, compact ? S.gap * 1.5 : 0)
            .background(RoundedRectangle(cornerRadius: compact ? S.corner : S.cornerButton)
                .fill(primary ? S.live : S.fg.opacity(0.12)))
            .frosted(compact ? S.corner : S.cornerButton)
        }
        .buttonStyle(.plain)
        .foregroundStyle(primary ? S.onLive : S.fg)
    }
}

public extension View {
    /// FROSTED GLASS UNDER A CONTROL'S OWN TINT, so the exercise drawing
    /// behind the session screen blurs where a control crosses it rather than
    /// showing through it line for line (his ask, 2026-10-06).
    ///
    /// The fourth exception to "no materials, no blurs", and it earns it the
    /// way the spotlight's did: the blur is not decoration, it is what keeps a
    /// 13 percent drawing from reading as scribble behind the text of a
    /// button. Applied AFTER the tint, which puts it BEHIND the tint - each
    /// `.background` goes under the last.
    ///
    /// `radius` matches the control's own shape; 0 for cells that sit in a
    /// clipped group, where the group rounds the corners.
    func frosted(_ radius: CGFloat) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial))
    }
}
