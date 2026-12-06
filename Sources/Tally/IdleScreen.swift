import SwiftUI
import TallyKit
#if canImport(UIKit)
import UIKit
#endif

/// THE IDLE SCREEN. Where every big choice lives.
///
/// His framing, and it is the right one: "that's where all the big choices live,
/// after that the user just executes". So the whole day is decided here - which
/// split, which exercises are in it, and what order they run in - and every
/// other state in the machine is execution with no decisions left in it.
///
/// **The lead is not picked. It is the first included row.** That is why a
/// separate lead picker disappeared: two controls for one fact is one too many,
/// and dragging an exercise to the top is a more direct way of saying "this
/// leads" than selecting it somewhere else.
///
/// NO SYSTEM CONTAINER ANY MORE. The exercise list was the one `List` in the
/// app, kept for `onMove`, and it never worked: about a quarter of drags that
/// started on the system reorder control went to the scroll view instead. Three
/// fixes failed - reserving a 44pt trailing strip, letting the List inset its
/// own rows, and a real `EditMode` binding with a tap recogniser instead of a
/// Button - which is the evidence that it was never the geometry AROUND the
/// handle but the handle's own hit area, which is not ours to widen. So the
/// reorder is hand-rolled over a plain `ScrollView` - and it lives in
/// `PlanList` now, shared with the plan editor, which was still on the `List`
/// this screen abandoned. Everything that gesture learned is in that one file.
struct IdleScreen: View {
    @EnvironmentObject private var store: Store
    /// One identity for the picker's filled block, so it travels between the
    /// three days instead of being redrawn in a new place.
    @Namespace private var picker
    /// Whether the new-exercise form is up.
    @State private var adding = false
    /// Whether the time budget choices are showing.
    @State private var budgeting = false
    /// The add-a-gym prompt, and what is typed in it.
    /// The weigh-in prompt, what is typed in it, and the info sheet.
    @State private var weighing = false
    @State private var typedWeight = ""
    @State private var showingInfo = false
    /// `more` open: the tile menu takes the bottom of the screen, as the session
    /// screen's does.
    @State private var moreOpen = false
    /// The gym panel, in place of the controls, and what it is typing.
    @State private var gymOpen = false
    /// The bodyweight panel's unit, and whether its field has the keyboard.
    @State private var weighKg = false
    @FocusState private var weightTyping: Bool
    @State private var gymEdit: GymEdit?
    @State private var gymName = ""
    @FocusState private var gymTyping: Bool
    /// Whether the history screen is up. VIEW STATE, not a machine state: see
    /// the note on `RecentScreen` for why reading history is not a seventh
    /// state. It lives in `store.place` rather than in `@State` so it survives
    /// the app being killed - reopening on idle after he had been reading a day
    /// was the thing being fixed.
    var body: some View {
        if store.place.screen == .recent {
            RecentScreen {
                store.place.screen = .machine
                // The emphasis belongs to the trip, not to the list.
                store.place.highlight = nil
                store.savePlace()
            }
        } else if showingInfo {
            InfoScreen { withAnimation(.easeInOut(duration: 0.18)) { showingInfo = false } }
        } else {
            building
        }
    }

    private var building: some View {
        // EVERY CONTROL AT THE BOTTOM (his ask, 2026-10-11, the session
        // screen's rule brought here): no IDLE title, no header row. The day's
        // list is on top; under it the presets and time, the split, then
        // `start` and `more`. Bodyweight, the gym and the info sheet, which sat
        // small in the header, are tiles in `more`.
        VStack(alignment: .leading, spacing: S.gap) {
            planList
            // THE FIRST TIME EACH PART OF THIS SCREEN COMES UP, one line on it.
            let tip = weighing ? "bodyweight" : gymOpen ? "gyms" : moreOpen ? "idleMore" : "idle"
            FirstTime(tip, FirstTime.text[tip] ?? "").id(tip)
            // NOT WHILE `more` IS OPEN (his ask, 2026-10-11): the menu is a
            // different question from which day it is.
            if !moreOpen && !gymOpen && !weighing { dayPicker.transition(.opacity) }
            trouble
            bottom
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Bodyweight

    /// HIS BODYWEIGHT, beside the gym: the next session carries it, the way it
    /// carries the gym. Typed, with `kg` on the end if that is the unit; a
    /// number that is not a bodyweight is refused. See `Store+Body`.
    private var weighIn: some View {
        MoreTileLabel(title: store.bodyweightText ?? "weigh in", icon: "scalemass",
                      caption: "bodyweight")
            .contentShape(Rectangle())
            .onTapGesture {
                weighKg = UserDefaults.standard.bool(forKey: "bodyweight.kg")
                typedWeight = store.bodyweightText.map {
                    $0.replacingOccurrences(of: " kg", with: "").replacingOccurrences(of: " lb", with: "")
                } ?? ""
                withAnimation(.easeInOut(duration: 0.2)) {
                    moreOpen = false
                    weighing = true
                }
            }
    }

    // MARK: - Which gym

    /// THE GYM, top right, as a menu: every gym he has trained at, most recent
    /// first, and a way to add one. A choice rebuilds the day for that gym,
    /// since every default comes from that gym's own log. See `Store+Gym`.
    private var gymMenu: some View {
        MoreTileLabel(title: store.gymName(store.lastGym), icon: "mappin", caption: "gym")
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) {
                    moreOpen = false
                    gymOpen = true
                }
            }
    }

    /// CLOSE A PANEL WITH A FIELD IN IT, KEYBOARD FIRST (his report,
    /// 2026-10-11: the keyboard rose smoothly and then vanished instead of
    /// sliding down). Pulling the field out from under the keyboard drops it
    /// with no animation, so the focus is let go first - the keyboard slides
    /// away - and the panel closes once it has.
    private func afterKeyboard(_ close: @escaping () -> Void) {
        weightTyping = false
        gymTyping = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(.easeInOut(duration: 0.2)) { close() }
        }
    }

    // MARK: - The bodyweight panel

    /// BODYWEIGHT, IN PLACE OF THE CONTROLS (his ask, 2026-10-11: the gym
    /// panel's treatment, no system popover). It was an alert with a text
    /// field. Now the bottom of the screen is the number, large and centred as
    /// in the tour, the lb / kg switch under it, then `cancel` and `save`.
    /// `save` is dim until the number reads as a bodyweight.
    private var weighPanel: some View {
        let n = Double(typedWeight.replacingOccurrences(of: ",", with: ".")) ?? 0
        let lb = weighKg ? n * Shown.lbPerKg : n
        let valid = (60...700).contains(lb)
        return VStack(spacing: S.gap) {
            Text("bodyweight")
                .font(S.font(size: S.small, weight: .bold))
                .foregroundStyle(S.dim)
            TextField("174", text: $typedWeight)
                .keyboardType(.decimalPad)
                .focused($weightTyping)
                .multilineTextAlignment(.center)
                .font(S.font(size: S.hero * 0.8, weight: .black))
                .monospacedDigit()
                .tint(S.live)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .onAppear { weightTyping = true }
            HStack(spacing: 0) {
                ForEach(["lb", "kg"], id: \.self) { unit in
                    let on = (unit == "kg") == weighKg
                    Text(unit)
                        .font(S.font(size: S.body, weight: on ? .black : .regular))
                        .foregroundStyle(on ? S.fg : S.dim)
                        .frame(width: 72, height: 40)
                        .background(RoundedRectangle(cornerRadius: S.cornerSmall)
                            .fill(on ? S.fg.opacity(0.18) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture { weighKg = unit == "kg" }
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: S.cornerStrip).fill(S.fg.opacity(0.08)))
            HStack(spacing: 8) {
                gymAction("cancel", "xmark") {
                    afterKeyboard { weighing = false }
                }
                gymAction("save", "checkmark", enabled: valid) {
                    store.setBodyweight(typedWeight + (weighKg ? " kg" : ""))
                    afterKeyboard { weighing = false }
                }
            }
        }
        .transition(.opacity)
    }

    // MARK: - The gym panel

    enum GymEdit: Equatable { case add, rename(String) }

    /// THE GYMS, IN PLACE OF THE CONTROLS (his ask, 2026-10-11: "I don't want
    /// the default glassy Apple thing; replace the controls with gym edit
    /// controls"). It was a system `Menu`. Now the bottom of the screen becomes
    /// a grid of gym tiles in `more`'s style - the chosen one lit, tap another
    /// to choose it - and under them `add`, `rename`, `remove` and `done`.
    /// Adding and renaming type into a field in the same place, with `save`
    /// and `cancel`; no alert. Remove only for a gym with no history, so no
    /// set is orphaned.
    @ViewBuilder private var gymPanel: some View {
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        if let edit = gymEdit {
            VStack(spacing: 8) {
                TextField("Gym name", text: $gymName)
                    .focused($gymTyping)
                    .font(S.font(size: S.body + 6, weight: .black))
                    .tint(S.live)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.10)))
                    .onAppear { gymTyping = true }
                LazyVGrid(columns: columns, spacing: 8) {
                    MoreTileLabel(title: "cancel", icon: "xmark")
                        .contentShape(Rectangle())
                        .onTapGesture { afterKeyboard { gymEdit = nil } }
                    MoreTileLabel(title: edit == .add ? "add" : "save", icon: "checkmark")
                        .contentShape(Rectangle())
                        .onTapGesture {
                            switch edit {
                            case .add:
                                store.addGym(gymName)
                            case .rename(let old):
                                store.renameGym(old, to: gymName)
                            }
                            afterKeyboard { gymEdit = nil }
                        }
                }
            }
            .transition(.opacity)
        } else {
            VStack(spacing: 8) {
                // NO HOLE (his ask, 2026-10-11): an odd gym out takes the
                // whole row, as `close` does in `more`.
                let all = store.gyms
                let paired = all.count % 2 == 0 ? all : Array(all.dropLast())
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(paired, id: \.self) { gym in gymTile(gym) }
                }
                if all.count % 2 == 1, let last = all.last { gymTile(last) }
                HStack(spacing: 8) {
                    gymAction("add", "plus") {
                        gymName = ""
                        gymEdit = .add
                    }
                    gymAction("rename", "pencil") {
                        gymName = store.gymName(store.lastGym)
                        gymEdit = .rename(store.lastGym)
                    }
                    gymAction("remove", "trash", danger: true,
                              enabled: !store.hasHistory(store.lastGym) && store.gyms.count > 1) {
                        store.removeGym(store.lastGym)
                    }
                    gymAction("done", "checkmark") { gymOpen = false }
                }
            }
            .transition(.opacity)
        }
    }

    /// One gym: its name, its session count, lit if it is the chosen one.
    private func gymTile(_ gym: String) -> some View {
        let sessions = store.liveSessions.filter { $0.gym == gym }.count
        return MoreTileLabel(title: store.gymName(gym), icon: "mappin",
                             caption: sessions == 0 ? "new" : "\(sessions) sessions",
                             on: gym == store.lastGym)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { store.selectGym(gym) }
            }
    }

    /// One of the panel's four actions: an icon over a word, a quarter wide.
    private func gymAction(_ title: String, _ icon: String, danger: Bool = false,
                           enabled: Bool = true, _ run: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(S.font(size: 18, weight: .bold))
            Text(title).font(S.font(size: S.small, weight: .bold))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .background(RoundedRectangle(cornerRadius: S.corner)
            .fill(danger ? S.danger.opacity(0.20) : S.fg.opacity(0.10)))
        .foregroundStyle(danger ? S.danger : S.fg)
        .opacity(enabled ? 1 : 0.35)
        .contentShape(Rectangle())
        .onTapGesture {
            guard enabled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { run() }
        }
    }

    // MARK: - Which day

    /// ONE ROUNDED STRIP, with a filled block that SLIDES to the day chosen.
    ///
    /// It was three tiles separated by one point gaps inside a square hairline
    /// box - a segmented control drawn the way they looked before anything had
    /// corners. Now it is one surface in the same 6pt language as the day cards,
    /// with no border around it and no rules between the options.
    ///
    /// THE SELECTION MOVES RATHER THAN APPEARING. `matchedGeometryEffect` gives
    /// the fill one identity across all three positions, so tapping `pull`
    /// slides the block there instead of switching one off and another on. It is
    /// the only thing on this screen that moves when tapped, and watching it go
    /// is what makes the three read as one control rather than three buttons.
    ///
    /// Radii are CONCENTRIC: the strip is 8, the inset is 3, so the block inside
    /// it is 5 and its corners sit parallel to the strip's rather than cutting
    /// across them.
    private var dayPicker: some View {
        // NO "DAY" CAPTION. Three split names in a strip say what they are.
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Split.allCases, id: \.self) { split in
                    let on = split == store.currentSplit
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.apply(.pickSplit(split))
                        }
                    } label: {
                        Text(split.rawValue)
                            .font(S.font(size: S.body, weight: on ? .bold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, S.gap)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: S.cornerSmall)
                                        .fill(S.fg.opacity(0.18))
                                        .matchedGeometryEffect(id: "day", in: picker)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(on ? S.fg : S.dim)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: S.cornerStrip).fill(S.fg.opacity(0.08)))
        }
    }

    // MARK: - Which exercises, in what order

    private var planList: some View {
        // NO "EXERCISES" CAPTION. It was the last caption on the screen and
        // only survived to carry the plus; the rows say what they are, and the
        // way to add one is now where a new row would land: after the last.
        //
        // WHILE ADDING, THE FORM TAKES THE LIST'S PLACE rather than sitting
        // inside it. The list's reorder lane covers its trailing edge, and a
        // form under that lane would lose every tap on its right-hand side.
        VStack(alignment: .leading, spacing: 4) {
            if adding {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        NewExercise(split: store.currentSplit) { name, unit, weight, symbol, art in
                            let ok = store.addExercise(name, split: store.currentSplit,
                                                       weight: weight, unit: unit,
                                                       symbol: symbol, art: art)
                            if ok {
                                withAnimation(.easeInOut(duration: 0.18)) { adding = false }
                            }
                            return ok
                        }
                        addToggle
                    }
                }
                .frame(maxHeight: .infinity)
                .transition(.opacity)
            } else {
                // THE ONE LIST, shared with the plan editor. Everything the
                // reorder learned lives in `PlanList`; this screen only says
                // where the rows come from and what a change to them means.
                PlanList(rows: store.planRows,
                         toggle: { store.apply(.toggleExercise($0)) },
                         move: { store.apply(.moveExercise(from: $0, to: $1)) },
                         footer: { addToggle })
                    .transition(.opacity)
                // THE SAME GAP AS EVERYWHERE ELSE on the screen: the stack
                // above is spaced 4, so this adds the rest of `S.gap`.
                // Hidden with the split picker while `more` is open: buttons he
                // will not press there have no reason to be on screen.
                if !moreOpen && !gymOpen && !weighing {
                    dayTools
                        .padding(.top, S.gap - 4)
                        .transition(.opacity)
                }
            }
        }
    }

    /// `+ new exercise`, or `x close` while the form is up.
    ///
    /// DRAWN AS ONE MORE ROW, on the same grid as the exercises above it: the
    /// glyph in the icon column, the words in the name column, the same height
    /// and padding. It was a small caption-sized pair floating at the edge,
    /// which read as a footnote rather than as the next row.
    ///
    /// It stops where the handle lane starts, and taps with `.onTapGesture`
    /// rather than a Button, for the same reason the rows do.
    private var addToggle: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: PlanRow.numbers, height: 1)
                Image(systemName: adding ? "xmark" : "plus")
                    .font(S.font(size: 18, weight: .semibold))
                    .frame(width: 28, height: 26)
                Text(adding ? "close" : "new exercise")
                    .font(S.font(size: S.body))
                    .lineLimit(1)
                Spacer(minLength: 8)
            }
            .padding(.leading, S.gap)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) { adding.toggle() }
            }
            Color.clear.frame(width: PlanRow.lane, height: 1)
        }
        .foregroundStyle(S.dim)
        .padding(.top, 2)
    }

    // MARK: - Reshaping the day

    /// THE PRESETS AND TIME, under the list they act on.
    ///
    /// Small pills rather than more big buttons: `start` is the move this
    /// screen is for and must stay the loudest thing on it. Each acts by
    /// rewriting the list above, which is still an ordinary list afterwards -
    /// drag it, toggle it, or press again. (Shuffle sat here until 2026-10-07.)
    ///
    /// THE TIME IS AN ESTIMATE FROM HIS OWN LOG (`Store.minutes(for:)`), and it
    /// is also the button: tapping it offers budgets below it. Under the
    /// estimate a budget switches exercises OFF, least important and latest
    /// first, never the leader; over it, it switches the ones he does most
    /// often back ON. Either way one tap on a row undoes it.
    private var dayTools: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                // THE TWO PRESET DAYS for this split, `push A` / `push B`.
                // Lit while the list IS that preset; tapping a row edits it in
                // place, and time leaves it untouched by changing
                // the list out from under it. See `Presets.swift`.
                ForEach(store.presets(for: store.currentSplit), id: \.id) { preset in
                    pill("\(store.currentSplit.rawValue) \(preset.name)", icon: nil,
                         on: store.activePresetID == preset.id) {
                        withAnimation(.easeInOut(duration: 0.22)) { store.applyPreset(preset.id) }
                    }
                }
                // THE THIRD: lit whenever the list is neither A nor B, which
                // is when an edit goes to it, or when he tapped it. With none
                // saved yet, a tap makes the list on screen custom.
                pill("custom", icon: nil,
                     on: store.activeSlotID == Store.customID(store.currentSplit)) {
                    withAnimation(.easeInOut(duration: 0.22)) { store.chooseCustom() }
                }
                Spacer()
                pill("~\(Int(store.plannedMinutes.rounded()))m", icon: "clock",
                     on: budgeting) {
                    withAnimation(.easeInOut(duration: 0.15)) { budgeting.toggle() }
                }
                // THE BUDGETS FLOAT ABOVE THE PILLS, in the app's one popover
                // (`Floating`), lifted clear of them (his ask, 2026-10-11: it sat too
                // low). BOTH WAYS: under the estimate trims, over it ADDS - the
                // exercises he does most often on this split first, while each still
                // fits. Numbers under a clock read as minutes.
                .floating($budgeting, lift: 16) {
                    HStack(spacing: 6) {
                        ForEach([30, 45, 60, 75, 90, 120], id: \.self) { budget in
                            pill("\(budget)", icon: nil,
                                 on: abs(Double(budget) - store.plannedMinutes) < 7.5) {
                                budgeting = false
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    store.fitDay(to: Double(budget))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// The small control both tools use: the `more` button's size and shape.
    private func pill(_ title: String, icon: String?, on: Bool, dim: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title).monospacedDigit()
            }
            .font(S.font(size: S.small))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: S.cornerPill)
                .fill(S.fg.opacity(on ? 0.16 : 0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(on ? S.fg : (dim ? S.rule : S.dim))
    }

    // MARK: - More

    private var closeTile: some View {
        MoreTileLabel(title: "close", icon: "xmark")
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { moreOpen = false }
            }
    }

    /// `START`, AND `MORE` BESIDE IT, exactly as the session screen has them
    /// (his ask, 2026-10-11). `more` is a tall cell the height of the big button;
    /// opened, it hides and the tiles take the whole width, with `close` as one of
    /// them. What used to be the `last legs 2 days ago` button lives in here now:
    /// RECENTS is a tile, and that sentence is its caption.
    @ViewBuilder private var bottom: some View {
        if weighing {
            weighPanel
        } else if gymOpen {
            gymPanel
        } else if moreOpen {
            // NO HOLE: `close` fills the odd cell, or spans the row under an
            // even count (same rule as the session's `more`, 2026-10-11).
            let others = (store.recentDays.isEmpty ? 0 : 2) + 3   // recents and csv come together
            VStack(spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                      spacing: 8) {
                if !store.recentDays.isEmpty {
                    MoreTileLabel(title: "recents", icon: "clock.arrow.circlepath",
                                  caption: lastLine)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // PLAIN: no day outlined, none opened, no scroll to a
                            // named one. The list is the list.
                            store.place.screen = .recent
                            store.place.highlight = nil
                            store.place.openDays = []
                            store.place.anchorDay = nil
                            store.savePlace()
                            moreOpen = false
                        }
                    // EVERYTHING, AS A FILE (GitHub #16), with the log it exports.
                    ShareLink(item: CSVExport(text: store.csv()),
                              preview: SharePreview("tally.csv")) {
                        MoreTileLabel(title: "export csv", icon: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                }
                weighIn
                gymMenu
                MoreTileLabel(title: "info", icon: "info.circle")
                    .contentShape(Rectangle())
                    .onTapGesture {
                        moreOpen = false
                        withAnimation(.easeInOut(duration: 0.18)) { showingInfo = true }
                    }
                if others % 2 == 1 { closeTile }
            }
            if others % 2 == 0 { closeTile }
            }
            .transition(.opacity)
        } else {
            HStack(alignment: .bottom, spacing: 8) {
                start
                moreButton
            }
        }
    }

    private var moreButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { moreOpen = true }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "ellipsis").font(S.font(size: S.body, weight: .bold))
                Text("more").font(S.font(size: S.small))
            }
            .frame(width: 72, height: S.buttonHeight)
            .background(RoundedRectangle(cornerRadius: S.cornerButton).fill(S.fg.opacity(0.08)))
            .frosted(S.cornerButton)
        }
        .buttonStyle(.plain)
        .foregroundStyle(S.dim)
    }

    /// `last legs 2 days ago`, or that he has never done this one.
    ///
    /// `today` rather than `0 days ago`: he trains near midnight, so a session
    /// from a few hours ago is the common case and a zero there looks like a bug.
    private var lastLine: String {
        let split = store.currentSplit.rawValue
        guard store.lastSameSplit != nil, let since = store.daysSinceSameSplit else {
            return "no previous \(split)"
        }
        switch since {
        case 0: return "last \(split) today"
        case 1: return "last \(split) yesterday"
        default: return "last \(split) \(since)d ago"
        }
    }

    /// NOTHING, unless the last sync failed.
    ///
    /// This was a permanent status row reporting every outcome, retry button and
    /// all. Sync now happens on its own at app open and when a day ends, and a
    /// sync that worked is not news - the app is local-first and a failed sync
    /// costs nothing, so success has nothing to say. Only the failure gets a
    /// line, and tapping it retries, because a problem with no way to act on it
    /// is worse than no message.
    @ViewBuilder private var trouble: some View {
        if let why = store.syncTrouble {
            Button { Task { await store.sync() } } label: {
                HStack {
                    Text(store.syncing ? "syncing..." : why)
                    Spacer()
                    Text("retry")
                }
                .font(S.font(size: S.small))
                .foregroundStyle(S.dim)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var start: some View {
        BigButton("start", icon: "play.fill", primary: true) { store.apply(.startSession) }
    }
}

/// NAMING A NEW EXERCISE, AND SAYING WHAT IT IS DONE ON.
///
/// Four facts, which is everything the app needs and nothing it does not: what
/// it is called, what the weight means, what it starts at, and which glyph it
/// draws. The split is the one the picker is already showing - he is standing
/// on the day he wants it in.
///
/// THE ONLY TEXT FIELD IN THE APP, and it is here because a name is the one
/// thing that cannot be picked from a list. Everything else on this form is a
/// choice between things that already exist.
///
/// A NAME THAT ALREADY EXISTS IS REFUSED rather than merged silently: the
/// constant owns its own names, and two rows meaning one machine would log to
/// the same key and read as one row that keeps changing its mind.
private struct NewExercise: View {
    let split: Split
    /// Returns false when the name is empty or already taken.
    let add: (String, TallyKit.Unit, Double, String, String?) -> Bool

    @State private var name = ""
    @State private var unit: TallyKit.Unit = .lb
    @State private var weight: Double = 45
    @State private var symbol = Icons.pickable[0]
    /// Which DRAWING, if he picked one. Nil means the glyph above.
    @State private var art: String?
    @State private var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("", text: $name, prompt: Text("name").foregroundStyle(S.rule))
                .font(S.font(size: S.body))
                .foregroundStyle(S.fg)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: S.cornerSmall).fill(S.fg.opacity(0.06)))
                .onChange(of: name) { _, _ in refused = false }

            // WHAT THE WEIGHT MEANS. Plates per side never converts to pounds -
            // the sled's own weight is unknown - so this is a real fact about
            // the exercise rather than a display preference.
            HStack(spacing: 1) {
                ForEach([TallyKit.Unit.lb, .bodyweight, .platesPerSide], id: \.self) { value in
                    Text(caption(value))
                        .font(S.font(size: S.small, weight: unit == value ? .bold : .regular))
                        .foregroundStyle(unit == value ? S.fg : S.dim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Rectangle().fill(S.fg.opacity(unit == value ? 0.20 : 0.06)))
                        .contentShape(Rectangle())
                        .onTapGesture { unit = value }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: S.cornerSmall))

            if unit != .bodyweight {
                ValueStepper(value: withUnit(weight, unit),
                             down: { weight = max(0, weight - step(up: false)) },
                             up: { weight += step(up: true) })
            }

            // THE PICTURES, AS THEMSELVES. A list of names would be a list of
            // words for pictures; the pictures are the whole point of picking.
            //
            // THE DRAWINGS COME FIRST, because one of them is usually the right
            // answer: the app's own exercises are matched to them by a table he
            // never sees, and an exercise he adds has no row in that table - so
            // this is the only way one of them can say "the pec deck" rather
            // than "a seat".
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(ExerciseArt.machines.sorted(), id: \.self) { option in
                        ArtView(machine: option, size: 30)
                            .foregroundStyle(art == option ? S.fg : S.dim)
                            .frame(width: 44, height: 40)
                            .background(RoundedRectangle(cornerRadius: S.cornerSmall)
                                .fill(S.fg.opacity(art == option ? 0.22 : 0.06)))
                            .contentShape(Rectangle())
                            .onTapGesture { art = (art == option) ? nil : option }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Icons.pickable, id: \.self) { option in
                        let on = symbol == option && art == nil
                        Image(systemName: option)
                            .font(S.font(size: 17))
                            .foregroundStyle(on ? S.fg : S.dim)
                            .frame(width: 40, height: 36)
                            .background(RoundedRectangle(cornerRadius: S.cornerSmall)
                                .fill(S.fg.opacity(on ? 0.20 : 0.06)))
                            .contentShape(Rectangle())
                            // Picking a symbol means picking the symbol, so it
                            // clears the drawing rather than leaving two
                            // answers on the form.
                            .onTapGesture { symbol = option; art = nil }
                    }
                }
            }

            Button {
                if !add(name, unit, unit == .bodyweight ? 0 : weight, symbol, art) {
                    refused = true
                }
            } label: {
                Text(refused ? "that name is taken" : "add to \(split.rawValue)")
                    .font(S.font(size: S.body, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: S.cornerSmall)
                        .fill((refused ? S.danger : S.fg).opacity(refused ? 0.20 : 0.18)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(refused ? S.danger : S.fg)
        }
        .padding(.bottom, 2)
    }

    private func caption(_ value: TallyKit.Unit) -> String {
        switch value {
        case .lb: return "lb"
        case .bodyweight: return "bodyweight"
        case .platesPerSide: return "plates"
        }
    }

    private func step(up: Bool) -> Double {
        SetConfig.weightStep(from: weight, unit: unit, up: up)
    }
}
