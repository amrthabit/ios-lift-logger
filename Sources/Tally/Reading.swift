import SwiftUI
import TallyKit

/// THE READING SCREENS' PIECES (2026-10-11): the info sheet, a split's card, the
/// exercise panel and the stats. His ask was that the screens "to be pondered
/// at" look the part and read better - they were one long column of the same
/// size of text, captions and paragraphs and number rows all alike, so nothing
/// told the eye where to land.
///
/// Four pieces, one language, so every reading screen is the same kind of page:
///
/// - `ReadingCard`: a section is a tonal block, the way a day is on the recent
///   screen, under a small tracked caption.
/// - `StatTiles`: the few numbers a page is about, large, two to a row. The eye
///   lands there first.
/// - `KeyValues`: everything else as a table - hairlines between rows, the label
///   dim on the left, the value bold and right aligned in tabular figures, so a
///   column of numbers lines up.
/// - `Steps`: how-to prose as numbered steps, dimmer than a heading and with air
///   between lines.

struct ReadingCaption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(S.font(size: S.small - 2, weight: .bold))
            .tracking(1.2)
            .foregroundStyle(S.dim)
    }
}

struct ReadingCard<Content: View>: View {
    let caption: String?
    @ViewBuilder let content: Content

    init(_ caption: String? = nil, @ViewBuilder content: () -> Content) {
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let caption { ReadingCaption(caption).padding(.leading, 4) }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
        }
    }
}

/// The headline numbers, two to a row. A value is a string, because the source
/// (`Totals`) already formats it - with its unit where it has one.
struct StatTiles: View {
    let tiles: [(value: String, label: String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                  spacing: 8) {
            ForEach(tiles.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tiles[i].value)
                        .font(S.font(size: 28, weight: .black))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(tiles[i].label)
                        .font(S.font(size: S.small, weight: .medium))
                        .foregroundStyle(S.dim)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
            }
        }
    }
}

/// A table of label and value. Hairlines BETWEEN rows, none above the first or
/// below the last, because the card's own edge is already there.
struct KeyValues: View {
    let rows: [(String, String)]
    /// The row number column, for the stats tasting menu ("keep 12, 40, 97").
    var numberedFrom: Int? = nil

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                if i > 0 {
                    Rectangle().fill(S.fg.opacity(0.08)).frame(height: 1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if let start = numberedFrom {
                        Text("\(start + i)")
                            .font(S.font(size: S.small - 2, weight: .medium))
                            .foregroundStyle(S.rule)
                            .frame(width: 26, alignment: .trailing)
                    }
                    Text(rows[i].0)
                        .font(S.font(size: S.small, weight: .medium))
                        .foregroundStyle(S.dim)
                    Spacer(minLength: 12)
                    Text(rows[i].1)
                        .font(S.font(size: S.small, weight: .bold))
                        .multilineTextAlignment(.trailing)
                }
                .monospacedDigit()
                .padding(.vertical, 9)
            }
        }
    }
}

/// Numbered how-to. The number in the live colour is the only colour on the
/// page, and it is what makes a run of paragraphs scannable.
struct Steps: View {
    let steps: [String]
    var numbered = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(steps.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if numbered {
                        Text("\(i + 1)")
                            .font(S.font(size: S.body, weight: .black))
                            .foregroundStyle(S.live)
                            .frame(width: 18, alignment: .leading)
                    }
                    Text(steps[i])
                        .font(S.font(size: S.body - 1))
                        .foregroundStyle(S.fg.opacity(0.86))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A screen's title row: the name, big, and the way out on the right.
/// THE TITLE AND NOTHING ELSE (his ask, 2026-10-11: "no back buttons up top,
/// keep most buttons down below"). The way out of a reading screen is a
/// `BigButton` at its foot, where the thumb is.
struct ReadingHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(S.font(size: S.title, weight: .black))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Totals {
    /// The four numbers a history is about, as tiles, and the rest as a table:
    /// one source (`rows`), split by label so the two can never disagree.
    static let tileLabels = ["days trained", "sessions", "sets", "tonnage"]

    static func split(_ rows: [(String, String)]) -> (tiles: [(value: String, label: String)],
                                                      rest: [(String, String)]) {
        let tiles = tileLabels.compactMap { label in
            rows.first { $0.0 == label }.map { (value: $0.1, label: label) }
        }
        return (tiles, rows.filter { !tileLabels.contains($0.0) })
    }
}
