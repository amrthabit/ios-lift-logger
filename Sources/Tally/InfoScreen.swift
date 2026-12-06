import SwiftUI
import TallyKit
#if canImport(UIKit)
import UIKit
#endif

/// THE INFO SHEET, from the `i` on the idle screen (2026-10-07).
///
/// His ask: "an info button that explains the whole app, who am i along with
/// credits and version and maybe debug info like build number". Four parts,
/// in that order, plain text: the release needs the credits somewhere in the
/// app anyway, and the debug block is what to read out when something is off.
struct InfoScreen: View {
    @EnvironmentObject private var store: Store
    let close: () -> Void
    /// The day card being read, if one is open.
    @State private var split: Split?

    var body: some View {
        if let split {
            SplitCard(split: split) {
                withAnimation(.easeInOut(duration: 0.18)) { self.split = nil }
            }
        } else {
            sheet
        }
    }

    /// WHICH PAGE OF THE SHEET (his ask, 2026-10-11): it was one long column -
    /// stats, the manual, the credits and the debug block - "too much info".
    /// The bottom row now holds `back` and a button per page, so each is short
    /// and the buttons sit where the thumb is.
    enum Page: String, CaseIterable { case stats, guide, about }
    @State private var page: Page = .stats

    private var sheet: some View {
        VStack(spacing: S.gap) {
            ScrollView {
                VStack(alignment: .leading, spacing: S.gap * 2.4) {
                    ReadingHeader(title: page == .stats ? appName : page.rawValue)
                    switch page {
                    case .stats: statsPage
                    case .guide: guidePage
                    case .about: aboutPage
                    }
                }
                .padding(.bottom, S.gap * 2)
            }
            .scrollIndicators(.hidden)
            .id(page)   // a new page starts at its top
            HStack(spacing: 8) {
                BigButton("back", icon: "chevron.left", compact: true, action: close)
                ForEach(Page.allCases, id: \.self) { p in
                    // THE PAGE ON SCREEN IS LIT, the rest dim. Not the live
                    // green: that is for the one button that starts something.
                    BigButton(p.rawValue, icon: nil, compact: true) { page = p }
                        .opacity(page == p ? 1 : 0.45)
                }
            }
        }
    }

    @ViewBuilder private var statsPage: some View {
                // WHAT HE HAS DONE, FIRST. The headline numbers as tiles, then
                // the rest of the everything-ever table. It sat at the bottom of
                // a debug block, under the manual, where nobody reads.
                let totals = Totals.split(Totals.rows(sessions: store.doc.sessions,
                                                      sets: store.doc.sets))
                VStack(alignment: .leading, spacing: 8) {
                    ReadingCaption("all time").padding(.leading, 4)
                    StatTiles(tiles: totals.tiles)
                }
                ReadingCard { KeyValues(rows: totals.rest) }

                cards

                moreStats
    }

    @ViewBuilder private var guidePage: some View {
                // THE BUZZ, for whoever said "not now" in the tour: asks again,
                // or if iOS already has a no, says where to change it.
                BigButton("turn on the ready buzz", icon: "bell", compact: true) {
                    Store.askForBuzz { granted in
                        if !granted {
                            Task { @MainActor in
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    await UIApplication.shared.open(url)
                                }
                            }
                        }
                    }
                }
                // THE TOUR AGAIN, on the guide page (his ask, 2026-10-11), for
                // showing someone or for checking it.
                // RESETS EVERYTHING (his ask, 2026-10-11): the tour and every
                // first-time tip with it.
                BigButton("replay the tour and tips", icon: "arrow.counterclockwise", compact: true) {
                    Coach.reset()
                    UserDefaults.standard.set(false, forKey: "onboarded")
                    UserDefaults.standard.set(true, forKey: "tourAgain")
                    close()
                }
                ReadingCard("how it works") {
                    Steps(steps: [
                        "Pick push, pull or legs. Tap an exercise to switch it off or on, and drag it by the handle on the right to change the order. The top one goes first.",
                        "Tap start. Then it is one button at a time: start set, end set, how many reps, how it felt.",
                        "While you rest, the battery fills as you recover, counting the reps the weight has in you. It turns green when you reach your target reps; tap it to change the target.",
                        "Under the exercise name: the lift's e1rm, the most you could lift once right now (ec1rm), and how today compares to your last five sessions. Swipe the card to change exercise between sets.",
                        "Every weight starts where you started it last time. Tap + or - to change it, hold them to go faster. Go up then back down and the step gets smaller, for odd plates. Tap lb to see kg.",
                    ])
                }

                ReadingCard("set it up once") {
                    Steps(steps: [
                        "Enter your bodyweight: tap the scale at the top. Pull-ups, dips and push-ups use it.",
                        "Train at more than one gym? Add each one with the gym name at the top. Machines differ between gyms, so each is tracked on its own.",
                        "Two different machines for the same movement are two exercises. Mixing them mixes your numbers.",
                    ])
                }

                ReadingCard("hidden moves") {
                    Steps(steps: [
                        "In a session, swipe the card to change exercise, or hold the dots under it and slide to jump. Edit plan reorders the whole day.",
                        "Tap the exercise card for everything you have done on it. Drag a finger along a chart to read each day.",
                        "Tap the weight on a barbell lift for the plates on each side. Tap the battery for your target reps, the clock for the reps-over-rest curve.",
                        "A past day: tap it in recents. Copy it as text or remove it from the bottom of its page.",
                    ], numbered: false)
                }

    }

    @ViewBuilder private var aboutPage: some View {
                // THE MATHS, IN WORDS (his ask, 2026-10-11): what the numbers on
                // the session screen are made of, with the real constants.
                // CHANGE THE MODEL, CHANGE THIS: it quotes Estimate and Reach.
                ReadingCard("the maths") {
                    Steps(steps: [
                        "Every set becomes an estimated max (e1rm). Reps to failure are your reps plus how many you had left: easy counts as 3 more, medium 1, heavy and failure 0. Then Fitbod's formula: max = weight x (1 + (reps - 1)^0.85 / d), where d = 4.58 ln(weight) - 6.17.",
                        "Tired sets are corrected for. Each set drains the muscles it works: a fast tank (36 percent of a hard set, coming back with a 195 second time constant) and a slow one (3 percent, gone for the day). A set done at 30 percent fatigue is read as if fresh you had 30 percent more reps in you.",
                        "The lift's e1rm is not your best ever. Each session's most trustworthy set (a heavy 8 says more than an easy 15) is averaged with the others, newer sessions counting more, with a 21 day half life. Only sets at this gym count.",
                        "At least N runs the formula backwards: the reps this weight has in it against that e1rm, minus today's fatigue, minus up to a quarter if the lift is not warmed up yet. Then rounded down. Checked against the log, it was true on 87 percent of working sets.",
                        "The battery is those reps against your target. The target sits at 80 percent, so a full battery is a quarter more than you asked for. It turns green at the target, and only targets you can reach within five more minutes of rest are offered.",
                        "ec1rm is the most you could lift once right now, with today's fatigue: where at least N would come to one. It is the least sure number here, because the model was never checked on singles.",
                    ])
                }

                ReadingCard("who made it") {
                    Text("Amr Thabit. I started as a beginner, and what a beginner needs is consistency and tracking, not a program. Push, pull, legs is as generic as it gets, so that is the default. The app remembers what you did and stays out of the way.")
                        .font(S.font(size: S.body - 1))
                        .foregroundStyle(S.fg.opacity(0.86))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ReadingCard("how it is built") {
                    Steps(steps: [
                        "SwiftUI, written and built on Linux. No Mac was used: xtool cross-compiles and signs it, and an open-source asset compiler makes the app icon.",
                        "It is uploaded to the App Store from Linux too, through the App Store Connect API.",
                        "The exercise drawings were made for this app: generated from written descriptions, then traced into vector shapes.",
                        Flavor.release
                            ? "Everything you log stays on your phone. There is no server and no account."
                            : "This build syncs to a home server and is backed up nightly.",
                    ], numbered: false)
                }

                ReadingCard("credits") {
                    KeyValues(rows: [("drawings", "made for this app"),
                                     ("symbols", "SF Symbols, Apple"),
                                     ("type", "Archivo, Omnibus-Type, OFL")])
                }

                ReadingCard("debug") { KeyValues(rows: debug) }

    }

    /// THE CARDS, quick: a day card per split, then every exercise he has
    /// done, most sets first. An exercise opens the same panel the session
    /// screen does; a day opens its own card (2026-10-07).
    private var cards: some View {
        VStack(alignment: .leading, spacing: 8) {
            ReadingCaption("cards").padding(.leading, 4)
            HStack(spacing: 8) {
                ForEach(Split.allCases, id: \.self) { split in
                    Text(split.rawValue)
                        .font(S.font(size: S.body, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.18)) { self.split = split }
                        }
                }
            }
            ExerciseRows(done: Totals.exercises(sessions: store.doc.sessions,
                                                sets: store.doc.sets, gym: store.lastGym))
        }
    }

    /// THE TASTING MENU (`MoreStats`): numbered straight through, so he can
    /// say "keep 12, 40 and 97" and the numbers mean one row each.
    private var moreStats: some View {
        let sections = MoreStats.sections(sessions: store.doc.sessions, sets: store.doc.sets)
        let starts = sections.indices.map { i in sections[..<i].reduce(1) { $0 + $1.1.count } }
        return VStack(alignment: .leading, spacing: S.gap * 2) {
            ReadingCaption("more stats, to pick from").padding(.leading, 4)
            ForEach(sections.indices, id: \.self) { i in
                ReadingCard(sections[i].0) {
                    KeyValues(rows: sections[i].1, numberedFrom: starts[i])
                }
            }
        }
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Tally"
    }

    private var debug: [(String, String)] {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var rows: [(String, String)] = [
            ("version", "\(version) (\(build))"),
            ("app id", Bundle.main.bundleIdentifier ?? "?"),
            ("build", Flavor.release ? "release" : "own, syncs"),
        ]
        #if canImport(UIKit)
        rows.append(("ios", UIDevice.current.systemVersion))
        #endif
        rows += [
            ("gyms", "\(store.gyms.count)"),
            ("bodyweight", store.bodyweightText ?? "not entered"),
        ]
        // The release build has no server, so it says nothing about one.
        if !Flavor.release { rows.append(("sync", store.syncTrouble ?? "ok")) }
        // The everything-ever numbers moved to the top of the sheet.
        return rows
    }
}


/// Exercises as tappable rows: the drawing, the name, the set count. Tapping one
/// opens its panel over everything, through `store.panel`. One card with
/// hairlines between the rows, like every table on a reading screen.
struct ExerciseRows: View {
    @EnvironmentObject private var store: Store
    let done: [Totals.Done]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(done.indices, id: \.self) { i in
                let row = done[i]
                if i > 0 {
                    Rectangle().fill(S.fg.opacity(0.08)).frame(height: 1).padding(.leading, 50)
                }
                HStack(spacing: 12) {
                    ExerciseIcon(row.machine, size: 26)
                        .frame(width: 28, height: 26)
                    Text(row.machine)
                        .font(S.font(size: S.body, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Text("\(row.sets)")
                        .font(S.font(size: S.small, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(S.dim)
                    Text("sets")
                        .font(S.font(size: S.small))
                        .foregroundStyle(S.rule)
                    Image(systemName: "chevron.right")
                        .font(S.font(size: S.small - 2, weight: .bold))
                        .foregroundStyle(S.rule)
                }
                .padding(.vertical, 11)
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.panel = Exercise(machine: row.machine, gym: row.gym)
                    }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.07)))
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }
}

/// A DAY CARD: one split's everything-ever numbers and its exercises. The
/// sheet's `Totals`, filtered to the split, so the two never disagree.
struct SplitCard: View {
    @EnvironmentObject private var store: Store
    let split: Split
    let close: () -> Void

    var body: some View {
        let sessions = store.doc.sessions.filter { $0.split == split }
        let ids = Set(sessions.map(\.id))
        let sets = store.doc.sets.filter { ids.contains($0.sessionId) }
        let totals = Totals.split(Totals.rows(sessions: sessions, sets: sets)
            .filter { $0.0 != "push / pull / legs" })
        VStack(spacing: S.gap) {
        ScrollView {
            VStack(alignment: .leading, spacing: S.gap * 2.4) {
                ReadingHeader(title: split.rawValue)
                StatTiles(tiles: totals.tiles)
                ReadingCard { KeyValues(rows: totals.rest) }
                VStack(alignment: .leading, spacing: 8) {
                    ReadingCaption("exercises").padding(.leading, 4)
                    ExerciseRows(done: Totals.exercises(sessions: sessions, sets: sets, gym: store.lastGym))
                }
            }
            .padding(.bottom, S.gap * 2)
        }
        BigButton("back", icon: "chevron.left", action: close)
        }
    }
}
