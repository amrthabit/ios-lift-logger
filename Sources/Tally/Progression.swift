import SwiftUI
import TallyKit

/// THE LIFT'S ef1RM OVER TIME, in the exercise panel (his ask, 2026-10-11:
/// "a simple progress chart per exercise, just ef1rm over time").
///
/// One dot a session: the estimate as it stood after that day - the same
/// recency and trust weighted ef1RM the panel leads with, so the last dot IS the
/// headline number. This gym only. The line is white, the last dot the live
/// green, on plain axes. Drag along it to
/// read any day; let go and the readout returns to the latest.
///
/// It replaces the session screen's old top-set line, which was taken OFF that
/// screen because a chart is a thing to read and reading is not the job between
/// sets. The panel is where he reads.
struct E1rmChart: View {
    struct Point { let date: Date; let value: Double }
    let points: [Point]
    let machine: String
    @Binding var holding: Bool
    @State private var held: Int?

    static func worthDrawing(_ points: [Point]) -> Bool { points.count >= 2 }

    /// PLAIN AXES (his ask, 2026-10-11): weights up the left on round ticks
    /// with faint grid lines, dates along the bottom, the plot in the corner
    /// they make. The best-ever rule went.
    /// FULL WIDTH (his ask, 2026-10-11): the weight labels sit inside the grid
    /// above their lines rather than in a column of their own, so the plot runs
    /// from the box's left edge.
    private static let left: CGFloat = 4
    private static let bottom: CGFloat = 18

    /// Round ticks spanning the values: 5, 10, 20 or 25 apart, three to five.
    private var ticks: [Double] {
        let lo = points.map(\.value).min() ?? 0, hi = points.map(\.value).max() ?? 1
        let raw = max(hi - lo, 10) / 4
        let step = [5.0, 10, 20, 25, 50].first { $0 >= raw } ?? 50
        let start = (lo / step).rounded(.down) * step
        let end = (hi / step).rounded(.up) * step
        return Array(stride(from: start, through: end, by: step))
    }

    private func place(_ i: Int, in size: CGSize) -> CGPoint {
        let lo = ticks.first ?? 0, hi = ticks.last ?? 1
        let w = size.width - Self.left - 6, h = size.height - Self.bottom
        let x = Self.left + (points.count > 1 ? w * CGFloat(i) / CGFloat(points.count - 1) : w / 2)
        let y = h * (1 - CGFloat((points[i].value - lo) / max(hi - lo, 1)))
        return CGPoint(x: x, y: y)
    }

    /// Up to four evenly spread sessions to put a date under.
    private var dated: [Int] {
        guard points.count > 1 else { return points.indices.map { $0 } }
        let n = min(4, points.count)
        return (0..<n).map { Int((Double($0) * Double(points.count - 1) / Double(n - 1)).rounded()) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // THE CAPTION, CENTRED, and nothing else up here: a reading is
            // taken off the axes, as on any chart (his ask, 2026-10-11).
            ReadingCaption("ef1rm over time")
                .frame(maxWidth: .infinity)
            GeometryReader { geo in
                let size = geo.size
                let h = size.height - Self.bottom
                let lo = ticks.first ?? 0, hi = ticks.last ?? 1
                ZStack(alignment: .topLeading) {
                    // Grid and weight ticks.
                    ForEach(ticks, id: \.self) { t in
                        let y = h * (1 - CGFloat((t - lo) / max(hi - lo, 1)))
                        Path { p in
                            p.move(to: CGPoint(x: Self.left, y: y))
                            p.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        .stroke(S.fg.opacity(0.08), lineWidth: 1)
                        Text(Shown.number(t, machine: machine))
                            .font(S.font(size: S.small - 3, weight: .bold))
                            .foregroundStyle(S.dim)
                            .monospacedDigit()
                            .fixedSize()
                            .position(x: Self.left + 16, y: max(7, y - 8))
                    }
                    // Date ticks.
                    ForEach(dated, id: \.self) { i in
                        let x = place(i, in: size).x
                        Path { p in
                            p.move(to: CGPoint(x: x, y: h))
                            p.addLine(to: CGPoint(x: x, y: h + 4))
                        }
                        .stroke(S.dim, lineWidth: 1)
                        Text(Self.day(points[i].date))
                            .font(S.font(size: S.small - 3, weight: .bold))
                            .foregroundStyle(S.dim)
                            .fixedSize()
                            .position(x: min(max(x, 18), size.width - 18), y: h + 12)
                    }
                    // The axes.
                    Path { p in
                        p.move(to: CGPoint(x: Self.left, y: 0))
                        p.addLine(to: CGPoint(x: Self.left, y: h))
                        p.addLine(to: CGPoint(x: size.width, y: h))
                    }
                    .stroke(S.dim, lineWidth: 1.5)
                    // The line.
                    Path { p in
                        for i in points.indices {
                            let pt = place(i, in: size)
                            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                        }
                    }
                    .stroke(S.fg, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    ForEach(points.indices, id: \.self) { i in
                        Circle()
                            .fill(i == points.count - 1 ? S.live : (i == held ? S.fg : S.dim))
                            .frame(width: i == held || i == points.count - 1 ? 9 : 6,
                                   height: i == held || i == points.count - 1 ? 9 : 6)
                            .position(place(i, in: size))
                    }
                    // READ OFF THE AXES (his ask, 2026-10-11: "simple and usable
                    // straight from 8th grade"): dashed lines from the point to
                    // each axis, the value tagged where the level line meets the
                    // weight axis, the date where the drop line meets the time
                    // axis - the way a chart is read in school.
                    if let held, points.indices.contains(held) {
                        let pt = place(held, in: size)
                        Path { p in
                            p.move(to: CGPoint(x: Self.left, y: pt.y))
                            p.addLine(to: pt)
                            p.addLine(to: CGPoint(x: pt.x, y: h))
                        }
                        .stroke(S.fg.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        tag(Shown.number(points[held].value.rounded(), machine: machine))
                            .position(x: Self.left + 20, y: pt.y)
                        tag(Self.day(points[held].date))
                            .position(x: min(max(pt.x, 26), size.width - 26), y: h + 12)
                    }
                }
                .contentShape(Rectangle())
                // READ ANY DAY: the finger's x picks the nearest session. The
                // panel's scroll is held still while a finger is on the chart.
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            if !holding { holding = true }
                            guard points.count > 1 else { return }
                            let step = (size.width - Self.left - 6) / CGFloat(points.count - 1)
                            let i = min(points.count - 1,
                                        max(0, Int(((drag.location.x - Self.left) / step).rounded())))
                            if i != held {
                                #if canImport(UIKit)
                                UISelectionFeedbackGenerator().selectionChanged()
                                #endif
                                held = i
                            }
                        }
                        .onEnded { _ in
                            holding = false
                            withAnimation(.easeOut(duration: 0.2)) { held = nil }
                        })
            }
            .frame(height: 150)
        }
    }

    /// A reading at an axis: the value on a solid tag that covers the tick
    /// label beneath it.
    private func tag(_ text: String) -> some View {
        Text(text)
            .font(S.font(size: S.small - 1, weight: .black))
            .monospacedDigit()
            .foregroundStyle(S.bg)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(S.fg))
    }

    private static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f.string(from: d).lowercased()
    }
}
