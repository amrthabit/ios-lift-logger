import SwiftUI
import TallyKit
import UIKit

/// THE SESSION SCREEN (his naming, 2026-10-11): one finished day, read in full.
/// It is what comes up when a day ends and what a day in Recents opens, so the
/// day he just did and the day from three weeks ago are the same page.
///
/// Top to bottom: the numbers as tiles; AS RUN, the day as the time axis the
/// recent list used to open into (work and rest pills, one second the same width
/// in both); then one container per exercise with its surprise against the
/// e1rm, every set, and the way into the exercise's own screen.
struct SessionContent: View {
    @EnvironmentObject private var store: Store
    let session: Session
    /// Only from Recents: a day that has just ended is not the place to remove
    /// it from, and the summary state is not a state to delete out from under.
    var removable = false
    var onRemoved: () -> Void = {}

    @State private var asRun = false
    @State private var copied = false
    /// The day as one picture, for `share`. Drawn once the page is up.
    @State private var picture: Image?
    @State private var confirming = false

    /// The last five finished, live sessions of this split before this one,
    /// averaged: what this day's tiles are read against.
    private var recent: (count: Int, minutes: Double?, sets: Double?, exercises: Double?, moved: Double?) {
        let before = store.liveSessions
            .filter { $0.split == session.split && $0.id != session.id
                && $0.endTs != nil && $0.startTs < session.startTs }
            .sorted { $0.startTs > $1.startTs }
            .prefix(5)
        guard !before.isEmpty else { return (0, nil, nil, nil, nil) }
        var minutes: [Double] = [], sets: [Double] = [], exercises: [Double] = [], moved: [Double] = []
        for day in before {
            let lines = store.breakdown(of: day)
            if let m = day.summary?.minutes ?? day.endTs.map({ Int($0.timeIntervalSince(day.startTs) / 60) }) {
                minutes.append(Double(m))
            }
            sets.append(Double(lines.reduce(0) { $0 + $1.sets.count }))
            exercises.append(Double(lines.count))
            let lb = lines.flatMap(\.sets).filter { $0.unit == .lb }
                .reduce(0) { $0 + $1.weight * Double($1.reps) }
            if lb > 0 { moved.append(lb) }
        }
        func mean(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        return (before.count, mean(minutes), mean(sets), mean(exercises), mean(moved))
    }

    /// The change against the average as a fraction, with how many days it is
    /// against; nil without both numbers.
    static func change(_ now: Double?, _ usual: Double?, over: Int) -> (Double, Int)? {
        guard let now, let usual, usual > 0 else { return nil }
        return (now / usual - 1, over)
    }

    var body: some View {
        let lines = store.breakdown(of: session)
        let sets = lines.reduce(0) { $0 + $1.sets.count }
        let minutes = session.summary?.minutes
            ?? session.endTs.map { max(0, Int($0.timeIntervalSince(session.startTs) / 60)) }
        let moved = lines.flatMap(\.sets)
            .filter { $0.unit == .lb }
            .reduce(0) { $0 + $1.weight * Double($1.reps) }
        let usual = recent
        let strength = store.strength(of: session)
        ScrollView {
            VStack(alignment: .leading, spacing: S.gap * 1.6) {
                // STRENGTH VS EXPECTED, THE HEADLINE, the whole width (his pick,
                // 2026-10-11): every exercise's best implied max against what
                // the log expected of it, averaged and weighted by its sets.
                // Each lift is read only against itself, so the day cannot look
                // strong by doing heavy lifts. An average e1RM across lifts was
                // the other idea, and it would have been.
                if let (change, count) = strength {
                    SessionTile(String(format: "%@%.1f%%", change >= 0 ? "+" : "", change * 100),
                                "strength vs expected, \(count) exercise\(count == 1 ? "" : "s")",
                                lead: change >= 0)
                }
                // EACH AGAINST THE RECENT AVERAGE (his ask, 2026-10-11), as the
                // exercise cards read against their expected e1RM: the mean of
                // the last five finished sessions of this split before this one.
                HStack(spacing: 8) {
                    // WHITE (his ask, 2026-10-11): green is for go, and for up.
                    SessionTile(minutes.map(String.init) ?? "-", "minutes",
                                change: Self.change(minutes.map(Double.init), usual.minutes, over: usual.count))
                    SessionTile("\(sets)", "sets",
                                change: Self.change(Double(sets), usual.sets, over: usual.count))
                }
                HStack(spacing: 8) {
                    SessionTile("\(lines.count)", "exercises",
                                change: Self.change(Double(lines.count), usual.exercises, over: usual.count))
                    SessionTile(moved > 0 ? Self.grouped(moved) : "-", "lb moved",
                                change: Self.change(moved > 0 ? moved : nil, usual.moved, over: usual.count))
                }

                // AS RUN: what Recent used to open into. Behind its own header
                // because it is a lot of axis, and the cards below are what most
                // visits are for.
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        ReadingCaption("as run")
                        Spacer()
                        Image(systemName: asRun ? "chevron.up" : "chevron.down")
                            .font(S.font(size: S.small, weight: .bold))
                            .foregroundStyle(S.dim)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.22)) { asRun.toggle() }
                    }
                    if asRun {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                                ExerciseRow(line: line, edit: { store.setDetail = $0 })
                                    .padding(.horizontal, S.gap)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(stripe(index))
                            }
                        }
                        .transition(.opacity)
                    }
                }
                .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
                .clipShape(RoundedRectangle(cornerRadius: S.corner))

                ForEach(lines.map(\.machine), id: \.self) { machine in
                    ExerciseCard(session: session, machine: machine)
                }

                HStack(spacing: 8) {
                    action(copied ? "copied" : "copy as text", "doc.on.doc") {
                        UIPasteboard.general.string = store.text(for: session)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.4))
                            copied = false
                        }
                    }
                    // SHARE THE DAY AS A PICTURE (his idea, 2026-10-11, in place
                    // of holding a day to show it big): the day drawn whole -
                    // strength, the tiles, every exercise with its sets - and
                    // handed to the share sheet.
                    if let picture {
                        ShareLink(item: picture,
                                  preview: SharePreview("\(session.split.rawValue) \(session.id)", image: picture)) {
                            MoreTileLabel(title: "share", icon: "square.and.arrow.up")
                        }
                        .buttonStyle(.plain)
                    }
                    if removable {
                        action("remove day", "trash", danger: true) { confirming = true }
                    }
                }
                .padding(.bottom, S.gap)
            }
        }
        .scrollIndicators(.hidden)
        .task { picture = ShareCard.render(session: session, store: store) }
        .alert("Remove \(session.split.rawValue) \(session.id)?", isPresented: $confirming) {
            Button("Remove", role: .destructive) {
                store.deleteDay(session.id)
                onRemoved()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Flavor.release ? "This is final." : "This is final on the phone. The server keeps a copy.")
        }
    }

    private func action(_ title: String, _ icon: String, danger: Bool = false,
                        _ run: @escaping () -> Void) -> some View {
        MoreTileLabel(title: title, icon: icon, danger: danger)
            .contentShape(Rectangle())
            .onTapGesture(perform: run)
    }

    private static func grouped(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: value)) ?? "\(Int(value))"
    }
}

/// A BIG TILE: the number, black and large, with what it counts under it. The
/// first is the live colour, because it says how long he was there.
struct SessionTile: View {
    let value: String
    let label: String
    var lead = false
    /// Against the recent average: the change, and over how many days.
    var change: (Double, Int)? = nil
    init(_ value: String, _ label: String, lead: Bool = false, change: (Double, Int)? = nil) {
        self.value = value; self.label = label; self.lead = lead; self.change = change
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(S.font(size: 44, weight: .black))
                .monospacedDigit()
                .foregroundStyle(lead ? S.live : S.fg)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(S.font(size: S.small, weight: .bold))
                .foregroundStyle(S.dim)
            // THE SURPRISE, the exercise cards' way: the change in its colour,
            // green when up, then what it is against.
            if let (change, over) = change {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String(format: "%@%.0f%%", change >= 0 ? "+" : "", change * 100))
                        .font(S.font(size: S.small + 1, weight: .black))
                        .monospacedDigit()
                        .foregroundStyle(change >= 0 ? S.live : S.fg)
                    Text("vs last \(over)")
                        .font(S.font(size: S.small - 3, weight: .bold))
                        .foregroundStyle(S.dim)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
    }
}

/// A DAY OPENED FROM RECENTS: the title, the session, and the way back.
struct SessionScreen: View {
    let session: Session
    /// The way out: `back` from Recents, `done` at the end of a session.
    var exit = "back"
    /// Removing the day: from Recents yes; not the day that just ended.
    var removable = true
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: S.gap) {
            // THE DATE BESIDE THE TITLE (his ask, 2026-10-11), right-aligned on
            // its baseline: the day and the time, two short lines.
            HStack(alignment: .lastTextBaseline) {
                ReadingHeader(title: session.split.rawValue)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Self.stamp(session.startTs, "EEE MMM d"))
                    Text(Self.stamp(session.startTs, "h:mm a"))
                }
                .font(S.font(size: S.small, weight: .bold))
                .foregroundStyle(S.dim)
                .fixedSize()
            }
            SessionContent(session: session, removable: removable, onRemoved: close)
                .frame(maxHeight: .infinity, alignment: .top)
            BigButton(exit, icon: exit == "done" ? "checkmark" : "chevron.left", action: close)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private static func stamp(_ d: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.dateFormat = format
        return f.string(from: d).lowercased()
    }
}

/// THE `MORE` TILE'S FACE, shared by the menus that use the grid: icon over a
/// word, an optional small caption above the word, danger in the one red.
struct MoreTileLabel: View {
    let title: String
    let icon: String
    var caption: String? = nil
    var danger = false
    /// The chosen one of a set of tiles (the gym panel): lit, not tinted.
    var on = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(S.font(size: 22, weight: .bold))
            VStack(spacing: 1) {
                if let caption {
                    Text(caption.uppercased())
                        .font(S.font(size: S.small - 3, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(S.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(title)
                    .font(S.font(size: S.small, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(
            danger ? S.danger.opacity(0.20) : S.fg.opacity(on ? 0.24 : 0.10)))
        .overlay {
            if on { RoundedRectangle(cornerRadius: S.corner).strokeBorder(S.live, lineWidth: 2) }
        }
        .foregroundStyle(danger ? S.danger : S.fg)
    }
}

/// THE DAY AS ONE PICTURE, for sharing (2026-10-11). Not the scrolling page:
/// a fixed card a screenshot could never get whole - the split and the date,
/// strength vs expected, the four numbers, then every exercise with its sets as
/// wrapping pills, so a long row is all there. Black, in the app's type.
struct ShareCard: View {
    @EnvironmentObject private var store: Store
    let session: Session

    @MainActor
    static func render(session: Session, store: Store) -> Image? {
        let renderer = ImageRenderer(content: ShareCard(session: session).environmentObject(store))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    var body: some View {
        let lines = store.breakdown(of: session)
        let sets = lines.reduce(0) { $0 + $1.sets.count }
        let minutes = session.summary?.minutes
            ?? session.endTs.map { max(0, Int($0.timeIntervalSince(session.startTs) / 60)) }
        let moved = lines.flatMap(\.sets).filter { $0.unit == .lb }
            .reduce(0) { $0 + $1.weight * Double($1.reps) }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .lastTextBaseline) {
                Text(session.split.rawValue.uppercased())
                    .font(S.font(size: 48, weight: .black))
                Spacer()
                Text(Self.stamp(session.startTs))
                    .font(S.font(size: S.small, weight: .bold))
                    .foregroundStyle(S.dim)
            }
            if let strength = store.strength(of: session) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(format: "%@%.1f%%", strength.change >= 0 ? "+" : "", strength.change * 100))
                        .font(S.font(size: 44, weight: .black))
                        .foregroundStyle(strength.change >= 0 ? S.live : S.fg)
                    Text("strength vs expected")
                        .font(S.font(size: S.small, weight: .bold))
                        .foregroundStyle(S.dim)
                }
            }
            HStack(alignment: .top, spacing: 22) {
                figure(minutes.map(String.init) ?? "-", "minutes")
                figure("\(sets)", "sets")
                figure("\(lines.count)", "exercises")
                if moved > 0 { figure(Self.grouped(moved), "lb moved") }
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 12) {
                        ExerciseIcon(line.machine, size: 36)
                            .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(line.machine)
                                .font(S.font(size: S.body, weight: .bold))
                            Flow(spacing: 5) {
                                // NO RESTS IN THE PICTURE (his ask, 2026-10-11):
                                // just the sets, compact.
                                ForEach(line.sets, id: \.id) { set in
                                    SetPill(weight: set.weightLabel,
                                            reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                                            load: nil, feel: set.feel, starred: [],
                                            pr: store.record(for: set) != nil)
                                }
                            }
                        }
                    }
                }
            }
            Text("tally")
                .font(S.font(size: S.small, weight: .black))
                .foregroundStyle(S.rule)
        }
        .foregroundStyle(S.fg)
        .padding(24)
        .frame(width: 400, alignment: .leading)
        .background(S.bg)
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(S.font(size: S.body + 6, weight: .black))
                .monospacedDigit()
            Text(label)
                .font(S.font(size: S.small - 2, weight: .bold))
                .foregroundStyle(S.dim)
        }
    }

    private static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d, h:mm a"
        return f.string(from: d).lowercased()
    }

    private static func grouped(_ value: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: value)) ?? "\(Int(value))"
    }
}

