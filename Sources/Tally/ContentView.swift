import SwiftUI
import TallyKit
#if canImport(UIKit)
import UIKit
#endif

/// A wrapper around the state machine, and deliberately nothing more.
///
/// The screen is laid out AS the machine: which state you are in, what that
/// state is for, what it needs from you, and every legal move out of it. The
/// buttons render `store.available`, so the screen cannot offer a move the
/// machine would refuse.
struct ContentView: View {
    @EnvironmentObject private var store: Store
    /// End session lives behind this. It happens once a session and should not
    /// sit beside a button pressed twenty times.
    @State private var menuOpen = false
    /// The plates popover, from a tap on the weight.
    @State private var platesOpen = false
    /// Where the weight stepper is, so the plates popover lets taps reach it.
    @State private var stepperFrame: CGRect = .zero
    /// The app's one popover, to keep the coach clear of it.
    @EnvironmentObject private var floating: FloatingCenter
    /// FIRST RUN: the tour, and the first session coaching itself. See
    /// `Onboarding`. `tourAgain` is Info > about's replay.
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("tourAgain") private var tourAgain = false
    @AppStorage("coaching") private var coaching = false
    /// The controls' height at rest, which every state keeps. See `sessionBody`.
    @AppStorage("controlsHeight") private var controlsHeight = 0.0
    /// The weight stepper's halving: which set it is for, the last direction
    /// pressed, and the fraction of a step it is down to. See `Stepper`.
    @State private var stepper = Stepper()
    /// Whether `discard session` has been tapped once. Reset whenever the menu
    /// closes, so it can never sit armed waiting for an unrelated tap later.
    @State private var armed = false
    /// Which recorded set is open for correction, if any.
    @State private var editing: UUID?
    /// How far past a boundary the finger has to be before it counts. A finger
    /// resting on a line is not asking for anything.
    private static let grace: CGFloat = 14
    /// Saved when the app leaves the foreground, so a kill from the app
    /// switcher does not lose where he was.
    @Environment(\.scenePhase) private var scenePhase
    /// Which exercise's history is open over the screen, if any. View state:
    /// it is a glance, and coming back into it after a kill would be a surprise.
    @State private var info: Exercise?
    /// True for a moment after edit sync moves the weight.
    @State private var flashing = false
    /// The PR line on screen right now, if a set just beat history.
    @State private var shownRecord: String?

    var body: some View {
        ZStack {
            S.bg.ignoresSafeArea()
            // THE EXERCISE, HUGE AND FAINT, behind the session screen (GitHub
            // #4, approved at low opacity). The card's icon was deliberately
            // brought down to the size of every other icon - "one size, one
            // meaning" - and this does not undo that: it is not an icon in a
            // list, it is the room he is standing in. Six percent is enough to
            // know at a glance which machine the screen is about, and too faint
            // to compete with a single number on it.
            // NOW INSIDE EACH CARD of the session deck (2026-10-11), so the
            // whole-screen drawing is off; `showsBackdrop` is false.
            if Self.showsBackdrop, store.place.screen != .plan,
               let machine = store.state.config?.exercise.machine, !isIdle {
                ExerciseIcon(machine, size: 320)
                    .foregroundStyle(S.fg)
                    .opacity(0.13)
                    // UNDER THE SAME BLUR as the screen in front of it. It
                    // sits outside the blurred group, so the info panel and
                    // the spotlight left it sharp behind everything else.
                    .blur(radius: store.spotlight == nil && info == nil ? 0 : 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .id(machine)
            }
            Group {
                // WHERE HE WAS LOOKING IS RESTORED, not reset. The machine
                // already survived a kill; the screen around it did not, so the
                // app reopened on idle no matter what he had been reading.
                if store.place.screen == .plan, store.openSession != nil {
                    // Only with a session to edit. A saved `plan` screen from a
                    // day that has since ended would otherwise open an editor
                    // with nothing in it.
                    PlanEditor { store.place.screen = .machine; store.savePlace() }
                } else if case .idle = store.state,
                          !onboarded, store.doc.sessions.isEmpty || tourAgain {
                    Onboarding { started in
                        onboarded = true
                        tourAgain = false
                        if started {
                            Coach.reset()
                            coaching = true
                            store.apply(.startSession)
                        }
                    }
                } else if case .summary = store.state, let day = store.summarised {
                    // THE DAY THAT JUST ENDED IS ITS HISTORY SCREEN (his ask,
                    // 2026-10-11): the same page Recents opens - strength vs
                    // expected, the tiles, as run, the exercise cards - with
                    // `done` for the way out, which finishes it.
                    SessionScreen(session: day, exit: "done", removable: false) {
                        store.apply(.finish)
                    }
                } else if case .idle = store.state {
                    // Every big choice lives on one screen. After it, the rest of
                    // the machine is execution with no decisions left in it.
                    IdleScreen()
                } else {
                    session
                }
            }
            .padding(S.gap)
            // THE BLUR IS APPLIED HERE, outside the padding, so it covers the
            // screen rather than stopping at the content's margins. It is also
            // why the spotlight lives in the Store and not in `RecentScreen`:
            // only this level is outside that padding.
            .blur(radius: store.spotlight == nil && info == nil && store.panel == nil && store.setDetail == nil ? 0 : 18)
            .disabled(store.spotlight != nil || info != nil || store.panel != nil || store.setDetail != nil)

            if let id = store.spotlight,
               let day = store.recentDays.first(where: { $0.id == id }) {
                Spotlight(day: day) {
                    withAnimation(.easeInOut(duration: 0.18)) { store.spotlight = nil }
                }
                .transition(.opacity)
            }

            // THE SAME OVERLAY AS THE SPOTLIGHT, for an exercise rather than a
            // day. Drawn here for the same reason: only this level is outside
            // the padding, so only here can the blur reach the edges.
            if let set = store.setDetail {
                SetDetail(set: set) {
                    withAnimation(.easeInOut(duration: 0.18)) { store.setDetail = nil }
                }
                .transition(.opacity)
            }
            if let shown = info ?? store.panel {
                ExerciseInfo(exercise: shown, weight: info == nil ? nil : store.state.config?.weight) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        self.info = nil
                        store.panel = nil
                    }
                }
                .transition(.opacity)
            }
        }
        .foregroundStyle(S.fg)
        .task {
            // SYNC AT APP OPEN. Once, here, rather than every time the idle
            // screen appears - idle is reached many times in a day and none of
            // those are new information. The other trigger is `endSession`.
            await store.sync()
            store.mirror()
        }
        .onChange(of: scenePhase) { _, phase in
            // Backgrounding is the last moment guaranteed before a kill, and
            // the only one a scroll position would otherwise be lost at.
            if phase != .active { store.savePlace() }
            // THE LOCK SCREEN IS PUT BACK ON EVERY RETURN AND EVERY LEAVE (his
            // report, 2026-10-11: nothing on the lock screen). The activity was
            // only started on a state change, so a session open across a kill
            // or a reinstall had none until the next set; and leaving is the
            // moment the lock screen is about to matter.
            store.mirror()
        }
    }

    private var isIdle: Bool {
        if case .idle = store.state { return true }
        return false
    }

    private var session: some View {
        sessionBody
            // TAPPING ANYWHERE ELSE CLOSES AN OPEN CORRECTION. The editor has no
            // save and nothing to lose, so the way out should be everything that
            // is not it - a tap recogniser on the whole screen, which every
            // control on it beats to its own touches.
            .contentShape(Rectangle())
            .onTapGesture {
                guard editing != nil else { return }
                withAnimation(.easeInOut(duration: 0.18)) { editing = nil }
            }
    }

    private var sessionBody: some View {
        VStack(alignment: .leading, spacing: S.gap) {
            // THE CARDS REPLACED THE STRIP (his call, 2026-10-11). See `deck`.
            // NO STATE TITLE (his ask, 2026-10-11: "not needed, more space
            // for exercise"). RESTING / COUNT / FEEL is already said by what
            // the bottom of the screen asks for; the card takes the room.
            if let flash = shownRecord {
                // THE PR FLASH (GitHub #8). Over the set stack, for a few
                // seconds, then gone: feedback at the moment, never a badge.
                Text(flash)
                    .font(S.font(size: S.small, weight: .semibold))
                    .foregroundStyle(S.bg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: S.cornerPill).fill(S.live))
                    .transition(.opacity)
            }
            deck
                .frame(maxHeight: .infinity)
                // THE FIRST SESSION'S COACH, above the card's set row (his ask,
                // 2026-10-11). WHILE A POPOVER IS UP it moves to the card's top,
                // under the stats: the clock's curve opens upward over the
                // card's lower half and hid the very line explaining it.
                .overlay(alignment: floating.shown == nil ? .bottom : .top) {
                    // ALWAYS ON NOW (2026-10-11): every tip shows once, ever,
                        // the first time its step or feature comes up - not
                        // only in the first session.
                    if true {
                        Coach(context: menuOpen ? "sessionMore" : onSummary ? "day" : nil)
                            .padding(.horizontal, 8)
                            .padding(floating.shown == nil ? .bottom : .top,
                                     floating.shown == nil ? 84 : 110)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: floating.shown == nil)
            // THE MENU TAKES THE BOTTOM WHEN IT IS OPEN, and everything the
            // screen normally offers goes away while it is. Leaving `end set`
            // and the stepper underneath a list of one-off controls means the
            // thumb that reaches for the usual place hits something rare, and
            // the menu is already the answer to "not the usual thing".
            //
            // `more` itself stays put above both, so the way out is where the
            // way in was.
            // THE CLOCK ROW SITS ABOVE WHATEVER THE STATE NEEDS, in every
            // state - over the stepper at READY, over the rep grid at COUNT,
            // over the feel list after it. `more` is on that row, so `more` is
            // in the same place on every screen of a session; a control that
            // moves between states is one he has to find each time.
            // THE CONTROLS ARE ONE BLOCK OF FIXED HEIGHT (his ask, 2026-10-11):
            // the height they have at rest, READY with the menu shut, held in
            // every state - lifting, count, feel, the menu - so the card above
            // never grows or shrinks as the controls change. Measured at rest,
            // remembered across launches, and laid out from the bottom up.
            VStack(spacing: S.gap) {
            clockRow
            // Not on the day page: the weight belongs to an exercise.
            if !menuOpen && !onSummary { payload.transition(.opacity) }
            // `MORE` BESIDE THE BIG BUTTON (his ask, 2026-10-11, as the canvas
            // drew it). It sat on the clock row, which put it in the middle of
            // the screen whenever there was no clock to share the row with. At
            // the bottom it is where the thumb already is, and it does not
            // move: the menu opens in the column beside it and `close` is in
            // the place `more` was.
            HStack(alignment: .bottom, spacing: 8) {
                VStack(spacing: S.gap) {
                    if menuOpen {
                        menu.transition(.opacity)
                    } else {
                        moves.transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                // NOT WHILE ANSWERING (his ask, 2026-10-11): at count and feel the
                // screen is two questions about the set just done, and a way out
                // to other things belongs to the moments between them.
                if !menuOpen && !store.state.isAnswering { trigger.transition(.opacity) }
            }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                if store.state.isReady && !menuOpen && !onSummary && h > 0 { controlsHeight = Double(h) }
            }
            .frame(height: controlsHeight > 0 ? CGFloat(controlsHeight) : nil, alignment: .bottom)
            // FADED, NOT CUT (his ask, 2026-10-11): swiping onto the day page
            // changes the controls without a transaction of its own - the deck
            // sets the page by scrolling - so the change is animated here.
            .animation(.easeInOut(duration: 0.25), value: onSummary)
        }
        // The first session over, the coaching is too.
        .onChange(of: store.openSession?.id) { _, now in
            if now == nil { coaching = false }
        }
        .onChange(of: store.recordFlash) { _, flash in
            guard let flash else { return }
            #if canImport(UIKit)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
            withAnimation(.easeInOut(duration: 0.2)) { shownRecord = flash.text }
            Task {
                try? await Task.sleep(for: .seconds(4))
                withAnimation(.easeInOut(duration: 0.4)) {
                    if shownRecord == flash.text { shownRecord = nil }
                }
            }
        }
    }

    /// THIS EXERCISE, AS A STACK THAT ONLY GROWS.
    ///
    /// Every line is appended once and never rewritten. A set gains its facts in
    /// the order they become known - weight, then reps, then feel - and a rest,
    /// once it has stopped, is finished forever.
    ///
    /// That rule is the fix for a row that kept changing on its own. There used
    /// to be ONE trailing rest line doing two different jobs: while resting it
    /// was "rest before the next set", but at COUNT the set just finished was
    /// not in the list yet, so the same line silently became "rest after this
    /// set" and restarted from zero. It read as the previous rest mutating from
    /// 3:00 to 0:05 and then, once the set landed, jumping back into place above
    /// it.
    ///
    /// The set in progress is now a real part of the stack rather than an
    /// absence, so nothing has to stand in for it.
    ///
    /// REST GETS ITS OWN LINE, BETWEEN the sets it separates. It is stored on
    /// the later set (rest taken BEFORE this one), so it is drawn ahead of that
    /// set rather than trailing the one before. Putting it inline made every row
    /// three facts wide and the weights stopped lining up with each other.
    ///
    /// THE POLISH PASS. It was a run of dim text all in one tone, so the set he
    /// is doing looked exactly like the four behind it and the numbers did not
    /// line up down the column. Four things changed, all of them about reading
    /// it at arm's length between sets:
    ///
    /// - **The sets are numbered.** How many are behind him is the fact he was
    ///   counting off the rows to get, and a column of 1 2 3 answers it without
    ///   being read.
    /// - **Columns, not a sentence.** The number, the set, the time under load
    ///   and the mark each hold their own place, so the loads line up down the
    ///   page and a heavier set is visible as a longer number rather than as
    ///   something to compare word by word.
    /// - **The live line is lit.** What is happening now is white and the record
    ///   behind it is dim; the running rest is the green used for the elapsed
    ///   clock, because it is the same fact in a smaller place.
    /// - **One surface.** The stack is a block like everything else on the
    ///   screen instead of loose text on the background.
    // MARK: - The deck

    /// The card scrolled to, by index into `deckRows`.
    @State private var deckIndex: Int?

    /// The day's exercises in order, and the current one if it is not among
    /// them (one picked from the plan editor's switched-off list).
    private var deckRows: [SetConfig] {
        var rows = store.planStrip.filter(\.included).map(\.config)
        if let current = store.state.config,
           !rows.contains(where: { $0.exercise == current.exercise }) {
            rows.append(current)
        }
        return rows
    }

    /// A finger is sliding along the dots.
    @State private var scrubbing = false
    /// Each dot's slot: wide enough to land a finger on, narrow enough that
    /// a dozen exercises fit the row.
    static let dotSlot: CGFloat = 20

    /// On the page past the last exercise: the day so far.
    private var onSummary: Bool { deckIndex == deckRows.count }

    /// THE DAY SO FAR, as the deck's last page: the same card, its title
    /// `today`, the session's numbers as tiles, and each exercise done with its
    /// set pills. Finishing is one tap away on it: `end session`.
    private var dayCard: some View {
        let lines = store.openSession.map { store.breakdown(of: $0) } ?? []
        let sets = lines.reduce(0) { $0 + $1.sets.count }
        let minutes = store.openSession.map { Int(Date().timeIntervalSince($0.startTs) / 60) } ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            Text("today")
                .font(S.font(size: S.body + 8, weight: .black))
            HStack(alignment: .top, spacing: 18) {
                ForEach([("\(minutes)", "minutes"), ("\(sets)", "sets"),
                         ("\(lines.count)", "exercises")], id: \.1) { tile in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tile.0)
                            .font(S.font(size: S.body + 2, weight: .black))
                            .monospacedDigit()
                        Text(tile.1)
                            .font(S.font(size: S.small - 3, weight: .bold))
                            .foregroundStyle(S.dim)
                    }
                }
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(lines) { line in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(line.machine)
                                .font(S.font(size: S.body, weight: .bold))
                            Flow(spacing: 5) {
                                ForEach(line.sets, id: \.id) { set in
                                    SetPill(weight: set.weightLabel,
                                            reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                                            load: nil, feel: set.feel, starred: set.edited ?? [])
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(S.gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }

    /// Whether the deck can be swiped right now: more than one card, between
    /// sets. The set strip's dead zone exists only then.
    private var deckScrolls: Bool { canPick && deckRows.count > 1 }

    /// Only between sets: mid-set and while answering, the exercise is fixed.
    private var canPick: Bool {
        if case .ready = store.state { return true }
        return false
    }

    /// THE EXERCISES AS CARDS, SIDE BY SIDE (his ask, 2026-10-11: "the sets
    /// could be inside the exercise's bounds, and previous / next exercises
    /// would look like current one's card"). The current one fills the width;
    /// the ones either side peek in at the edges as the same card. Swipe to go
    /// to one, which is what tapping a pill in the strip did.
    ///
    /// THE STRIP IS GONE, his call over keeping it as an index. Its other two
    /// jobs - reordering, and adding a switched-off exercise - are in `edit
    /// plan`, which already did both. The faint drawing that sat behind the
    /// whole screen is inside each card now, so it belongs to its exercise.
    @ViewBuilder private var deck: some View {
        let rows = deckRows
        let at = rows.firstIndex { $0.exercise == store.state.config?.exercise }
        if !rows.isEmpty {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    // A GAP AS WIDE AS THE MARGIN, so a neighbour starts exactly
                    // at the screen's edge and none of it shows.
                    LazyHStack(spacing: S.gap) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, config in
                            card(config, current: i == at)
                                .containerRelativeFrame(.horizontal)
                                .id(i)
                        }
                        // THE DAY SO FAR, one page past the last exercise (his
                        // ask, 2026-10-11). On it, `start set` is `end session`.
                        dayCard
                            .containerRelativeFrame(.horizontal)
                            .id(rows.count)
                    }
                    .scrollTargetLayout()
                }
                // FULL WIDTH, on the same margin as the controls below (his ask,
                // 2026-10-11). The neighbours no longer peek in at the edges;
                // the dots say there are more.
                .contentMargins(.horizontal, S.gap, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $deckIndex)
                .scrollDisabled(!canPick)
                .padding(.horizontal, -S.gap)
                .onAppear { deckIndex = at }
                .onChange(of: at) { _, now in
                    withAnimation(.easeInOut(duration: 0.25)) { deckIndex = now }
                }
                .onChange(of: deckIndex) { _, now in
                    guard let now, now != at, rows.indices.contains(now) else { return }
                    if canPick {
                        Coach.did("swiped")
                        editing = nil
                        // ANIMATED, so the weight, stepper, battery and clock
                        // below change in place rather than blinking out and
                        // back (his ask, 2026-10-11).
                        withAnimation(.easeInOut(duration: 0.3)) {
                            store.apply(.pickExercise(rows[now]))
                        }
                    } else {
                        deckIndex = at
                    }
                }
                if rows.count > 1 {
                    // HOLD AND SLIDE TO SCRUB (his ask, 2026-10-11), like the
                    // iOS page dots: each dot is a fixed slot, the finger's x
                    // over the row picks the slot, the deck follows with a
                    // tick per step. A tap is the same, one slot. The gesture
                    // sits on the row, which never moves, so its local x is
                    // steady. Between sets only, like the swipe.
                    let count = rows.count + 1
                    HStack(spacing: 0) {
                        // DONE IS GREEN (his ask, 2026-10-11): an exercise with
                        // sets today that he has moved off. There is no planned
                        // set count to measure against, so "moved on, having
                        // done some" is what done means. The one on screen is
                        // white, the rest dim.
                        ForEach(rows.indices, id: \.self) { i in
                            let here = i == (deckIndex ?? at ?? 0)
                            let done = i != at && !doneToday(rows[i].exercise).isEmpty
                            Circle()
                                .fill(here ? S.fg.opacity(0.8) : done ? S.live : S.fg.opacity(0.2))
                                .frame(width: here && scrubbing ? 9 : 6, height: here && scrubbing ? 9 : 6)
                                .frame(width: Self.dotSlot)
                        }
                        // The day page's dot is a flag, the end of the row.
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(S.fg.opacity(onSummary ? 0.8 : 0.3))
                            .frame(width: Self.dotSlot)
                    }
                    .frame(height: 30)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                guard canPick else { return }
                                scrubbing = true
                                let slot = min(count - 1, max(0, Int(drag.location.x / Self.dotSlot)))
                                if slot != deckIndex {
                                    #if canImport(UIKit)
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    #endif
                                    withAnimation(.easeOut(duration: 0.15)) { deckIndex = slot }
                                }
                            }
                            .onEnded { _ in scrubbing = false }
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, -8)
                }
            }
        }
    }

    /// ONE EXERCISE'S CARD. The current one carries everything the card and the
    /// set stack used to: the name, the reading, the target, and the sets with
    /// the rests between them. A neighbour shows its name and what it has done
    /// today, at the same size, so the deck reads as one kind of thing.
    private func card(_ config: SetConfig, current: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // THE NAME, LARGE (2026-10-11 cleanup): the card's title, in the
            // weight's black. Tapping it opens the exercise panel; the info
            // icon that sat beside it is gone, one way in is enough.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(config.exercise.machine)
                    .font(S.font(size: S.body + 8, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                // NO WEIGHT UP HERE (his ask, 2026-10-11): once a set starts,
                // the live pill at the card's foot already says `135` or `bw`.
            }
            // ON EVERY CARD, not just the current one (his ask, 2026-10-11): the
            // stats popped in and out as a card slid to the middle. Now a swipe
            // only slides; the battery-shown rule applies to the current card.
            ReadingLine(config: config, batteryShown: current && batteryShown)
            if let target = store.target(for: config.exercise) {
                HStack(spacing: 6) {
                    Image(systemName: "scope")
                    Text("target \(Shown.number(target.weight, machine: target.exercise.machine))x\(target.reps)"
                         + (target.note.map { "  \($0)" } ?? ""))
                        .lineLimit(2)
                }
                .font(S.font(size: S.small))
                .foregroundStyle(S.dim)
            }
            Spacer(minLength: 0)
            if current {
                history
            } else {
                let done = doneToday(config.exercise)
                // THE SAME FLOW as the current card's, so sliding one to the
                // middle changes nothing about how its sets look.
                SetStrip(count: done.count, phase: "", guarded: deckScrolls) {
                    ForEach(Array(done.enumerated()), id: \.element.id) { index, set in
                        if index > 0, let rest = set.restS {
                            RestPill(text: clock(rest))
                        }
                        SetPill(weight: set.weightLabel,
                                reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                                load: set.loadLabel, feel: set.feel, starred: set.edited ?? [],
                                pr: store.record(for: set) != nil)
                    }
                }
            }
        }
        .padding(S.gap)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // ITS OWN DRAWING, faint, in the card's lower right: what used to be
        // the whole-screen backdrop, now bound to the exercise it shows.
        // CENTRED AND FITTED, never cropped (2026-10-11 cleanup): it ran off
        // the card's edge, which read as an accident rather than a backdrop.
        .background {
            GeometryReader { geo in
                ExerciseIcon(config.exercise.machine,
                             size: min(geo.size.width, geo.size.height) * 0.78)
                    .foregroundStyle(S.fg)
                    .opacity(0.08)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .allowsHitTesting(false)
        }
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(current ? 0.08 : 0.05)))
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
        // TAP ANYWHERE ON THE CARD for the exercise panel (his question,
        // 2026-10-11: "where did exercise info go?" - the name alone was too
        // hidden a way in once the icon went). A set pill's own tap, which
        // opens it for correction, still wins on the pill.
        .contentShape(RoundedRectangle(cornerRadius: S.corner))
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) { info = config.exercise }
        }
    }

    private func doneToday(_ exercise: Exercise) -> [LiftSet] {
        guard let session = store.openSession else { return [] }
        return store.doc.sets
            .filter { $0.sessionId == session.id && $0.exercise == exercise }
            .sorted { $0.seq < $1.seq }
    }

    /// True while the battery is up beside the weight: resting, at READY.
    private var batteryShown: Bool {
        if case .ready(_, let since) = store.state { return since != nil }
        return false
    }

    /// THE DAY'S SETS OF THIS EXERCISE, as a flow of pills at the foot of the
    /// card, and the correction editor under them when one is open.
    ///
    /// NO SCROLL VIEW ANY MORE (2026-10-11). It was there for a column of a
    /// dozen rows; a wrapping row of compact pills is a line or two. It also
    /// made the current card's sets sit about 20pt off its neighbours' - its
    /// own spacing and a scroll-to marker under them - so they jumped as a
    /// card slid to the middle. Now both are built the same way: a spacer, then
    /// the flow, flush to the bottom.
    @ViewBuilder private var history: some View {
        let done = store.setsHere
        VStack(alignment: .leading, spacing: 8) {
            SetStrip(count: done.count, phase: store.state.name, guarded: deckScrolls) {
                ForEach(Array(done.enumerated()), id: \.element.id) { index, set in
                    if index > 0, let rest = set.restS {
                        RestPill(text: clock(rest))
                    }
                    recorded(set)
                }
                pending
            }
            .animation(.easeOut(duration: 0.25), value: store.state.name)
            if let id = editing, let set = done.first(where: { $0.id == id }) {
                SetEditor(set: set, indent: 0) { weight, reps, feel in
                    store.editSet(set.id, weight: weight, reps: reps, feel: feel)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A SET THAT HAS BEEN RECORDED, as a pill. Tapping it opens it for
    /// correction under the stack; tapping it again closes it.
    @ViewBuilder private func recorded(_ set: LiftSet) -> some View {
        SetPill(weight: set.weightLabel,
                reps: "\(set.reps)" + (set.partials > 0 ? "+\(set.partials)p" : ""),
                load: set.loadLabel, feel: set.feel, starred: set.edited ?? [],
                live: false, open: editing == set.id, pr: store.record(for: set) != nil)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) {
                    editing = editing == set.id ? nil : set.id
                }
            }
    }

    /// The set being done right now, one fact at a time. Each state appends
    /// what it has just learned and nothing else, so the pills before it never
    /// move:
    ///
    ///     READY     the rest, still running
    ///     LIFTING   that rest, stopped for good, and a pill with the weight
    ///     COUNT     ...the time it took, and the next rest already running
    ///     FEEL      ...and the reps
    ///
    /// When the set is finally recorded these are replaced by the real pill and
    /// they are the SAME values (the frozen rest equals the `restS` that gets
    /// stored), so nothing on screen moves at the moment of recording.
    @ViewBuilder private var pending: some View {
        switch store.state {
        case .ready:
            // NO REST PILL AT READY (his ask, 2026-10-11): the big clock beside
            // the weight is the same number, and two of it read as two things.
            EmptyView()

        case .lifting(let config, let startedAt):
            restBefore(startedAt)
            SetPill(weight: config.lineLabel, reps: "", load: nil, feel: nil, starred: [], live: true)

        case .count(let config, let startedAt, let endedAt):
            restBefore(startedAt)
            // THE TIME IT TOOK, THE MOMENT THE SET ENDS (his ask, 2026-10-11),
            // not after reps and feel: the same `Int(end - start)` the store
            // will write, so the pill does not change when the set lands.
            SetPill(weight: config.lineLabel, reps: "",
                    load: "\(Int(endedAt.timeIntervalSince(startedAt)))s", feel: nil,
                    starred: [], live: true)
            // NO REST PILL: the big countdown on the clock row is this rest
            // (his ask, 2026-10-11, same as READY).

        case .feel(let config, let reps, let durationS, let endedAt):
            // `.feel` carries the duration rather than the start, so the start
            // is derived - the same instant COUNT was showing.
            restBefore(endedAt.addingTimeInterval(-Double(durationS)))
            SetPill(weight: config.lineLabel, reps: "\(reps)", load: "\(durationS)s",
                    feel: nil, starred: [], live: true)

        default:
            EmptyView()
        }
    }

    /// The rest that ended when this set began, stopped and final. Only when
    /// there is a set of THIS exercise before it, the same rule the recorded
    /// pills follow, or a pill would appear now and vanish when the set landed.
    @ViewBuilder private func restBefore(_ startedAt: Date) -> some View {
        if !store.setsHere.isEmpty, let previous = store.lastSet {
            RestPill(text: clock(max(0, Int(startedAt.timeIntervalSince(previous.at)))))
        }
    }

    // MARK: - What this state needs

    @ViewBuilder private var payload: some View {
        switch store.state {
        case .idle:
            EmptyView()          // IdleScreen owns this state

        case .summary:
            summaryBlock

        case .ready(let config, let restSince):
            VStack(alignment: .leading, spacing: S.gap) {
                // THE PROGRESSION LINE IS OUT, at his request. Between sets he
                // is looking at the number he is about to lift and the clock
                // telling him when; a chart of where that number has been is a
                // thing to read, and this is the one screen where reading is
                // not the job. `Progression.swift` stays - the drawing was
                // never the problem, the placement was.
                // The ONLY thing to pick before a set. Target is gone: it was an
                // intention, and the rep grid highlights the last actual set
                // instead, which is a fact. Bodyweight gets no stepper because
                // there is no weight to pick.
                if config.isAdjustable {
                    // THE WEIGHT IS THE GIANT THING (redesign, 2026-10-11). It is
                    // the one number he acts on at READY, so it is the largest
                    // type on the screen, `hero`, centred over the stepper that
                    // moves it. The stepper's middle cell says only the unit now,
                    // and tapping it still flips lb and kg.
                    // THE WEIGHT IS EXACTLY CENTRED, with the battery on its left
                    // and the rest clock on its right (his ask, 2026-10-11). The
                    // two side slots are the same fixed width whether or not
                    // anything is in them, so the number never shifts when a
                    // rest begins.
                    // BOTTOM-ALIGNED to the number's baseline: the battery and the
                    // clock sit flush with the foot of the digits (his ask,
                    // 2026-10-11), not floating at the middle of a tall line.
                    // A FIXED-HEIGHT ROW WITH THE BASELINE ON ITS BOTTOM EDGE
                    // (his ask, 2026-10-11). It was an HStack sized by the
                    // weight's own line: the line's descent sat under the digits
                    // as a gap above `lb`, and when a wide weight scaled down
                    // the line shrank, so the stepper moved and the gap changed.
                    // Now the row is the digits' cap height, and everything
                    // hangs off its bottom edge as overlays that cannot resize
                    // it: the weight by its baseline (the descent overlaps the
                    // gap below, where digits draw nothing), the battery flush
                    // bottom-left, the clock flush bottom-right.
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: S.hero * 0.74)
                        .overlay(alignment: Alignment(horizontal: .center, vertical: .lastTextBaseline)) {
                            Text(config.heroLabel)
                                .font(S.font(size: S.hero, weight: .black))
                                .monospacedDigit()
                                // THE DIGITS ROLL to the next exercise's weight.
                                .contentTransition(.numericText())
                                .animation(.easeInOut(duration: 0.3), value: config.heroLabel)
                                // TAP FOR THE PLATES (his ask, 2026-10-11), on a
                                // barbell lift: what goes on each side.
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if Self.onABar(config) { platesOpen.toggle() }
                                }
                                // THE STEPPER STAYS LIVE UNDER IT (his ask,
                                // 2026-10-11): `-` and `+` change the weight and
                                // the plates follow; any other tap closes it.
                                .floating($platesOpen, passThrough: [stepperFrame]) {
                                    PlatesPanel()
                                }
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, Self.slot)
                        }
                        .overlay(alignment: .bottomLeading) {
                            // BEFORE THE FIRST SET TOO (2026-10-11): it reads the
                            // model now, not the rest, so with nothing done it
                            // is simply the fresh "at least N".
                            BatteryView(config: config, since: restSince ?? Date())
                        }
                        // Flush bottom-right, mirroring the battery bottom-left.
                        .overlay(alignment: .bottomTrailing) {
                            if let restSince {
                                RestClock(config: config, since: restSince)
                                    .padding(.trailing, 0.75)   // the battery sits 0.75 in from its edge
                            }
                        }
                    // Reads the CURRENT config each press rather than the one
                    // captured when the view was built: holding fires this many
                    // times, and a captured value would apply the same delta to
                    // the same stale weight over and over.
                    //
                    // THE SAME STEPPER THE EDITORS USE, from `Editing.swift`.
                    // It was its own component with its own paddings, which is
                    // how a stepper ends up three sizes in one app.
                    // BODYWEIGHT STEPS ADDED WEIGHT, or assisted below zero:
                    // a plus-minus sign says so.
                    ValueStepper(value: config.unit == .lb ? Shown.suffix(config.exercise.machine)
                                     : config.unit == .bodyweight ? "\u{00B1} " + Shown.suffix(config.exercise.machine)
                                     : "plates",
                                 down: { nudge(up: false) },
                                 up: { nudge(up: true) },
                                 tap: config.unit != .platesPerSide ? {
                                     store.toggleKg(config.exercise.machine)
                                     // A new unit is a new ladder: snap onto it
                                     // and start its steps over. `Stepper`, tested.
                                     apply(weight: stepper.flip(config.weight,
                                         to: Shown.ladder(unit: config.unit,
                                                          machine: config.exercise.machine)))
                                 } : nil)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(FloatingSpace.name))
                    } action: { stepperFrame = $0 }
                }
            }

        case .lifting:
            EmptyView()          // the clock is up on the `more` row

        case .count:
            // NO CAPTION. Fifteen numbers in a grid, on the screen that has
            // just watched a set end, are not something the word REPS was
            // explaining.
            RepGrid(hint: store.repHint) { store.apply(.reps($0)) }

        case .feel:
            // NO CAPTION HERE EITHER. The rep count it carried is already in
            // the stack above, on the line for the set it belongs to, and a
            // list whose every row is a word for how it went does not need to
            // be told it is about how it went.
            FeelGrid { store.apply(.feel($0)) }
        }
    }

    /// What the day came to. Shown before the last button, because ending a
    /// session should not be the final act with nothing to show for it.
    /// THE END OF THE DAY (his ask, 2026-10-11: "an important point"). The
    /// numbers first, as tiles, then the best set of each exercise as a card of
    /// rows with their drawings - what the day amounted to, readable at a glance
    /// and worth a screenshot. From the frozen summary, so it is what the day
    /// WAS when it closed; only the tonnage reads the sets, since the summary
    /// never held it.
    @ViewBuilder private var summaryBlock: some View {
        if let session = store.summarised {
            SessionContent(session: session)
        }
    }

    // MARK: - Where you can go

    /// THE ONE MOVE THE SCREEN IS FOR, AT THE SIZE OF THE ONE ON EVERY OTHER
    /// SCREEN. `start set` and `end set` are pressed twenty times a session,
    /// standing up, often without looking - and they were the same cell as
    /// `skip to next` sitting under them. `BigButton` is what `start` and `back`
    /// already are elsewhere, so this is the app's existing answer rather than a
    /// new one.
    ///
    /// EVERYTHING ELSE IS BEHIND `...`. A second option beside the button he
    /// actually wants is a thing to read every single time; `skip to next`
    /// happens a handful of times a day and can afford the extra tap.
    @ViewBuilder private var moves: some View {
        if onSummary && canPick {
            // ON THE DAY PAGE, THE BIG BUTTON ENDS THE DAY (his ask, 2026-10-11).
            BigButton("end session", icon: "flag.checkered", primary: true) {
                store.apply(.endSession)
            }
        } else {
        ForEach(Array(store.available.filter(isPrimary).enumerated()),
                id: \.offset) { _, move in
            if move == .startSet, case .ready(let config, let since) = store.state, since != nil {
                // GREEN WHEN THE BATTERY IS PAST ITS NOTCH, grey while it is
                // still charging (his ask, 2026-10-11): the button says go when
                // the tank does. Re-read every second, like the battery.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    BigButton(move.label, icon: move.symbol,
                              primary: BatteryView.isReady(store, config, at: context.date)) {
                        store.apply(move)
                    }
                }
            } else {
                // GREEN ONLY FOR GO. Starting is the move the screen exists to
                // make, and it is the one filled with the live colour; ending a
                // set or finishing is the same size, quieter.
                BigButton(move.label, icon: move.symbol,
                          primary: move == .startSet || move == .startSession) { store.apply(move) }
            }
        }
        }
    }

    /// The width of each side slot beside the weight, equal on both sides so the
    /// number is exactly centred.
    /// The battery's and the clock's slots beside the weight: wider since
    /// 2026-10-11 (his ask: "bigger, so they take more space beside the weight").
    static let slot: CGFloat = 92

    static let showsBackdrop = false

    /// Whether a lift is loaded on a barbell, by its name. The app does not
    /// record equipment, and plates on a dumbbell or a stack would be nonsense.
    static func onABar(_ config: SetConfig) -> Bool {
        guard config.unit == .lb else { return false }
        let name = config.exercise.machine.lowercased()
        return ["barbell", "squat", "deadlift", "rdl"].contains { name.contains($0) }
            && !name.contains("machine") && !name.contains("smith")
    }


    private func isPrimary(_ move: Move) -> Bool {
        switch move {
        case .startSession, .startSet, .endSet, .finish: return true
        default: return false
        }
    }

    /// EVERYTHING THAT IS NOT THE MOVE OF THE MOMENT, one tap away.
    ///
    /// `back` IS GONE, and correcting a set is why. It stepped one transition
    /// and dropped whatever set that transition recorded - a blunt instrument
    /// from when a wrong number could only be fixed by unwinding the day to
    /// before it. Now any recorded set can be corrected in place, on this screen
    /// or on a past day, with a `*` beside each field that was touched.
    ///
    /// That left two ways to fix one mistake, and they disagreed about what a
    /// log is. Correcting says the set happened and this is what it came to;
    /// `back` said it never happened. The second is a lie about all but the
    /// last few seconds, and it was the one sitting one tap from `end set`. His
    /// word for keeping both was the right one: confusing.
    @ViewBuilder private var menu: some View {
        // TILES, TWO ACROSS (his ask, 2026-10-11): square-ish targets side by
        // side rather than long thin bars, the icon over the word, and `close`
        // is one of them - `more` itself hides while this is open so the grid
        // has the whole width.
        // NO HOLE (his ask, 2026-10-11, from a screenshot: an odd number of
        // tiles left `close` alone with an empty cell beside it). `close` is
        // always LAST: with an odd count of other tiles it fills the empty cell,
        // with an even count it is a full-width bar under them. Every other
        // tile keeps its place either way; only `close` changes width.
        let others = 3 + (store.takenOption == nil || onSummary ? 0 : 1)   // edit plan, end session, discard, taken
        VStack(spacing: 8) {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                  spacing: 8) {
            if menuOpen {
                // NO `next exercise` (his ask, 2026-10-11): the deck goes to
                // any exercise in any order between sets - swipe the card or
                // scrub the dots.
                //
                // THE MACHINE-TAKEN SWAP STAYS (his call, same day: "that was
                // useful"): it is not navigation, it REWRITES the plan by the
                // day's rules - swap with the next, else a stand-in, else push
                // it later - and remembers the machine was taken. See
                // `Store.takenOption`.
                // Not on the day page: there is no machine there to be taken.
                if !onSummary, let swap = store.takenOption {
                    Cell(swap.short, icon: swap.symbol, caption: Store.TakenSwap.caption, tile: true) {
                        afterClosing { store.applyTaken(swap) }
                    }
                }
                // Swap something in, out or around without ending the day. See
                // `PlanEditor` - it edits only what has not happened yet.
                Cell("edit plan", icon: "slider.horizontal.3", tile: true) {
                    store.place.screen = .plan
                    store.savePlace()
                    menuOpen = false
                    armed = false
                }
                Cell("end session", icon: "flag.checkered", tile: true) {
                    store.apply(.endSession)
                    menuOpen = false
                    armed = false
                }
                // DISCARD IS NOT END SESSION. End keeps the day and freezes its
                // summary; this throws the whole thing away as though it never
                // happened, which is what a session started by mistake or
                // abandoned in the car park needs.
                //
                // It asks twice. "Nothing is one mistap from disappearing" is a
                // standing rule here and it applies hardest to the control that
                // can bin an hour of work - and the second tap costs nothing on
                // something pressed a handful of times a year.
                Cell(armed ? "discard, for real" : "discard session",
                     icon: "trash", danger: true, tile: true) {
                    if armed {
                        store.discardSession()
                        menuOpen = false
                        armed = false
                    } else {
                        armed = true
                    }
                }
                if others % 2 == 1 { closeTile }
            }
        }
        if menuOpen && others % 2 == 0 { closeTile }
        }
    }

    private var closeTile: some View {
        Cell("close", icon: "xmark", tile: true) {
            withAnimation(.easeInOut(duration: 0.2)) {
                menuOpen = false
                armed = false
            }
        }
    }

    /// THE CLOCK AND `more` SHARE A ROW, and this is the fix for gaps that
    /// read unevenly: each of them taking a whole row of its own put two bands
    /// where the screen only had two things, and the empty half of each band
    /// looked like extra space that nothing else had. One is tall and on the
    /// left, the other is small and on the right, and neither is in the other's
    /// way - so their hitboxes live on the same row and the gaps above and
    /// below are the same gap as everywhere else.
    /// CLOSE FIRST, THEN ACT. The menu's own lines are worked out from the
    /// state, so acting while it was still on screen rewrote them under his
    /// finger - `next exercise` changed the `taken` line below it mid-fade.
    /// The change lands once the menu has gone.
    private func afterClosing(_ action: @escaping () -> Void) {
        withAnimation(.easeInOut(duration: 0.2)) {
            menuOpen = false
            armed = false
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        }
    }

    private var clockRow: some View {
        // BOTTOM ALIGNED. The clock is four times the height of the button, so
        // centring it left `more` floating in the middle of a tall band with
        // nothing to line up with. On the baseline it sits level with the
        // bottom of the digits, which is the edge the next block starts from.
        HStack(alignment: .bottom, spacing: S.gap) {
            // THE CLOCK NEVER GIVES WAY. A pill beside `more` once squeezed
            // it; the controls take what is left, the digits take what they need.
            timer
                .fixedSize()
                .layoutPriority(1)
            Spacer(minLength: 0)
        }
    }

    /// Whichever clock the state has. Counting down to the next set, or up
    /// through the one being done.
    @ViewBuilder private var timer: some View {
        switch store.state {
        case .ready(_, _):
            // THE BATTERY MOVED BESIDE THE WEIGHT (2026-10-11), see `payload`.
            EmptyView()
        case .lifting(_, let startedAt):
            Elapsed(from: startedAt)
        case .count(_, _, let endedAt), .feel(_, _, _, let endedAt):
            Countdown(from: endedAt, seconds: 180)
        default:
            EmptyView()
        }
    }

    private var trigger: some View {
            // SMALL, AND OVER TO THE RIGHT. It is the way to the things he does
            // not do - a full width bar for that was the same size as `end set`,
            // which is the thing he does twenty times an hour.
            // NO SPACER OF ITS OWN: one here claimed all the free width and
            // pushed what sat beside it away. The clock row right-aligns it.
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        menuOpen.toggle()
                        armed = false
                    }
                } label: {
                    VStack(spacing: 6) {
                        // BOTH MARKS ARE ALWAYS THERE, one faded out. A
                        // symbol `.replace` effect draws its swap where the
                        // old glyph WAS, so when the button slid as the menu
                        // opened, the mark stayed behind for the length of the
                        // effect. Two ordinary views cross-fading move with the
                        // button like the word beside them does. Fixed width,
                        // because the dots are wider than the cross.
                        ZStack {
                            Image(systemName: "ellipsis").opacity(menuOpen ? 0 : 1)
                            Image(systemName: "xmark").opacity(menuOpen ? 1 : 0)
                        }
                        .font(S.font(size: S.body, weight: .bold))
                        .frame(height: 20)
                        // THE WORDS THE SAME WAY AS THE MARKS: both present, one
                        // faded. A text content transition drew "close" in its
                        // final place before the sliding button arrived there.
                        // Fixed to the wider word, so the button keeps its size.
                        ZStack {
                            Text("more").opacity(menuOpen ? 0 : 1)
                            Text("close").opacity(menuOpen ? 1 : 0)
                        }
                    }
                    .font(S.font(size: S.small))
                    // THE BIG BUTTON'S HEIGHT AND CORNER, a third of its width
                    // or so: one row of two things, the one he presses and the
                    // one he does not.
                    .frame(width: 72, height: S.buttonHeight)
                    .background(RoundedRectangle(cornerRadius: S.cornerButton)
                        .fill(S.fg.opacity(menuOpen ? 0.16 : 0.08)))
                    .frosted(S.cornerButton)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(menuOpen ? S.fg : S.dim)
                // ONE PIECE WHEN IT MOVES. Without this the words were laid out
                // and animated as views of their own, and arrived before the
                // pill around them; a geometry group moves the label with the
                // button's own frame.
                .geometryGroup()
    }

    private func apply(weight: Double) {
        guard let config = store.state.config else { return }
        var next = config
        next.weight = weight
        store.apply(.edit(next))
    }

    // MARK: - Helpers

    /// One press of the weight stepper, read fresh from the machine.
    ///
    /// GOING BACK HALVES THE STEP, for this set (2026-10-07, his rule: "if user
    /// hits plus then minus then decrease increments by half for current set").
    /// 135, plus, 140, minus, 137.5: overshooting and coming back is the
    /// gesture for "smaller than that". Each reversal halves again, down to a
    /// quarter. A new set or a new exercise starts back at the full step.
    private func nudge(up: Bool) {
        guard let config = store.state.config else { return }
        var next = config
        next.weight = stepper.press(
            up: up, from: config.weight,
            ladder: Shown.ladder(unit: config.unit, machine: config.exercise.machine),
            key: "\(config.exercise.machine)#\(store.setsHere.count)",
            // BODYWEIGHT GOES BELOW ZERO, for an assisted machine; never past
            // all of him.
            floor: config.unit == .bodyweight
                ? -(store.openSession?.bodyweight ?? Estimate.bodyweightDefault) : 0)
        store.apply(.edit(next))
    }
}

// MARK: - Clocks

/// A counting clock, driven by SwiftUI rather than by a Timer we own.
///
/// THE JANK THIS FIXES: the old version held a `@State now` updated by a
/// `Timer.publish` subscribed when the VIEW was created. A clock starting later
/// therefore rendered its full duration once and then jumped by however long
/// that subscription had already been running - which read as 3:00 sitting
/// still and then snapping to 2:58.
///
/// `TimelineView(.periodic)` schedules from the moment this view appears, so the
/// first frame is already right and every one after it is a second apart.
private struct Countdown: View {
    let from: Date
    let seconds: TimeInterval

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = Int(seconds - context.date.timeIntervalSince(from))
            Text(clock(max(0, remaining)))
                .font(S.font(size: 64, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(remaining > 0 ? S.fg : S.live)
                // TRIMMED TO THE DIGITS. A 64pt line is about 76pt tall, and
                // the dozen points of leading it carries sat on top of the gaps
                // either side of it - so the clock looked spaced differently
                // from everything else on the screen while every gap was in fact
                // the same. The digits are half that height; nothing clips.
                .frame(height: 64)
        }
    }
}

/// THE GAP BETWEEN TWO SETS, as a pill smaller and quieter than a set's.
/// THE REST BETWEEN TWO SETS: the time alone, no pill, between the two set
/// pills it separates (`135x8 ||| 2:10 140x8 |||`).
struct RestPill: View {
    let text: String
    var live = false

    var body: some View {
        // JUST THE TIME, no chevron (his ask, 2026-10-11).
        Text(text)
            .font(S.font(size: S.small - 2, weight: .bold))
            .monospacedDigit()
        .foregroundStyle(live ? S.live : S.dim)
        .lineLimit(1)
    }
}

/// THE SETS IN ONE LINE THAT SCROLLS SIDEWAYS, the newest always in view
/// (his ask, 2026-10-11: "not stack, instead scroll horizontally at the end,
/// last always in view"). Anchored to the trailing end, and brought back there
/// whenever a set lands or the state moves on. A swipe that starts on this row
/// scrolls the sets; anywhere else on the card it changes exercise.
struct SetStrip<Content: View>: View {
    let count: Int
    let phase: String
    /// Whether the cards around this strip can be swiped at all. Only then is
    /// there a second swipe to keep apart from this one, so only then is the
    /// dead zone there (his ask, 2026-10-11).
    var guarded = true
    /// Whether the row's scroll reaches out to the card's edges (the session
    /// card, where it runs edge to edge). Off in the as-run rows and "last
    /// time", where an icon sits beside it: there the row stays inside its
    /// own frame, so a long one scrolls away under its own edge, not up to
    /// the icon (his report, 2026-10-11).
    var bleed = true
    @ViewBuilder let content: Content
    /// The scroll view's own width, so a short row can be pushed to its end.
    @State private var width: CGFloat = 0
    /// The pills' own width.
    @State private var pills: CGFloat = 0
    /// Whether the pills are wider than the row: only then is there anything
    /// to scroll, and only then a dead zone to keep the deck's swipe apart.
    private var scrolls: Bool { count > 0 && pills > (bleed ? width - S.gap : width) + 1 }

    private static var end: String { "set-row-end" }
    /// TO THE NEWEST, A BEAT LATE (his ask, 2026-10-11: "should auto scroll
    /// to the right when a new set is getting logged"). Scrolling in the same
    /// moment the state changed went to where the end USED to be: the new pill
    /// was not laid out yet. Twice, because the pill also eases to its width.
    private func toEnd(_ scroller: ScrollViewProxy) {
        Task { @MainActor in
            for delay in [60, 320] {
                try? await Task.sleep(for: .milliseconds(delay))
                withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(Self.end, anchor: .trailing) }
            }
        }
    }

    /// How far past the pills, above and below, a swipe still scrolls them.
    private static var reach: CGFloat { 32 }
    /// The band above that reach where a drag does nothing at all.
    private static var dead: CGFloat { 18 }

    var body: some View {
        ScrollViewReader { scroller in
            // A BIG HITBOX, THE SAME LOOK (his ask, 2026-10-11): the row is a
            // thin strip, so a swipe meant for the sets kept landing on the card
            // and changing exercise. The scroll view is padded well above and
            // below its pills to take the touch, and the padding is taken back
            // outside it so nothing moves on screen.
            ScrollView(.horizontal, showsIndicators: false) {
                // ONE RIGHT EDGE FOR EVERY ROW (his report, 2026-10-11: as-run
                // rows did not line up on the right). A row that fits sat in a
                // trailing frame inside the side padding; a row that overflows
                // was scrolled until its end marker touched the view's edge,
                // past that padding - so long rows ended a padding further
                // right. Now the marker IS the right inset, and there is no
                // trailing padding: either way the last pill ends S.gap in.
                HStack(spacing: 5) {
                    content
                    Color.clear.frame(width: bleed ? S.gap - 5 : 0, height: 1).id(Self.end)
                }
                // PILLS NEVER SQUEEZE (his report, 2026-10-11: `1...x5` in last
                // time). A row a hair too wide had its first pill truncated
                // instead of scrolling; at its own width it scrolls.
                .fixedSize(horizontal: true, vertical: false)
                // Without the bleed the last pill ends at the frame's edge, on
                // the same line as the name above it.
                .padding(.trailing, bleed ? 0 : -5)
                // How wide the pills are, to know whether the row scrolls.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pills = $0 }
                // ANCHORED BOTTOM RIGHT (his ask, 2026-10-11): a row shorter
                // than the card sits at its end, newest in the corner, and
                // grows leftward; longer, it scrolls and starts at the end.
                .frame(minWidth: max(0, bleed ? width - S.gap : width), alignment: .trailing)
                .padding(.vertical, Self.reach)
                .padding(.leading, bleed ? S.gap : 0)
                .contentShape(Rectangle())
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // A ROW THAT FITS DOES NOT SCROLL (his ask, 2026-10-11), so a swipe
            // across it goes to the deck; taps on its pills still work.
            .scrollDisabled(!scrolls)
            // OUT TO THE CARD'S EDGES as well (his ask, same day): the card's
            // side padding is taken back, and given to the content, so the
            // pills stay put and the strip's touch runs edge to edge.
            .padding(.vertical, -Self.reach)
            .padding(.horizontal, bleed ? -S.gap : 0)
            .defaultScrollAnchor(.trailing)
            // A DEAD ZONE above the strip's touch area (his ask, 2026-10-11:
            // "so conflicts are never happening"). A drag that starts in it
            // scrolls nothing - neither the sets nor the cards - so there is
            // a clear band between "swipe the sets" and "swipe the exercise"
            // instead of a border where a finger could go either way.
            // NO SETS, NO STRIP TO SPEAK OF (his report, 2026-10-11): an empty
            // row still took touches over its big hitbox and its dead zone, so
            // swipes and taps there went nowhere. Both only while there are
            // sets to scroll.
            .allowsHitTesting(count > 0)
            .overlay(alignment: .top) {
                if guarded && scrolls {
                Color.clear
                    .frame(height: Self.dead)
                    .contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 0))
                    // Its bottom on the top of the strip's touch area: the
                    // pills' top, less the reach.
                    .alignmentGuide(.top) { $0[.bottom] }
                    .offset(y: -Self.reach)
                    .padding(.horizontal, -S.gap)
                }
            }
            .onAppear { scroller.scrollTo(Self.end, anchor: .trailing) }
            .onChange(of: count) { _, _ in toEnd(scroller) }
            .onChange(of: phase) { _, _ in toEnd(scroller) }
        }
    }
}

/// A LEFT-TO-RIGHT FLOW that wraps, each row's items centred on one line. The
/// set pills and the rests between them.
struct Flow: Layout {
    var spacing: CGFloat = 6

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(Int, CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((i, size))
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(width, subviews)
        let height = rows.reduce(0) { $0 + ($1.map(\.1.height).max() ?? 0) }
            + spacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map { $0.reduce(0) { $0 + $1.1.width } + spacing * CGFloat(max(0, $0.count - 1)) }.max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            let h = row.map(\.1.height).max() ?? 0
            var x = bounds.minX
            for (i, size) in row {
                subviews[i].place(at: CGPoint(x: x, y: y + h / 2), anchor: .leading,
                                  proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += h + spacing
        }
    }
}

/// ONE SET AS A PILL: `145x8`, how long it took, how it felt. A star marks a
/// field he went back and changed, beside the field and not on the pill, because
/// "this set was edited" and "this rep count was edited" are different claims.
///
/// IT FILLS IN ORDER AND SMOOTHLY: weight first, then the time, then the reps
/// (the `x` arrives with the number it separates), then the feel mark. Each
/// piece fades and scales in from the left, and the pill eases to its new width
/// on the same ease, so a set being logged grows rather than flickers.
struct SetPill: View {
    let weight: String
    let reps: String
    let load: String?
    let feel: Feel?
    let starred: [String]
    var live = false
    var open = false
    /// A PR, marked on the pill (his ask, 2026-10-11).
    var pr = false

    /// A COMPACT PILL (his ask, 2026-10-11): `135x8 |||`, in a row of them.
    /// The time under load shows only while the set is live; recorded, the
    /// set's panel has it.
    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 0) {
                Text(weight)
                star("weight")
                if !reps.isEmpty {
                    Text("x").foregroundStyle(S.dim)
                    Text(reps)
                    star("reps")
                }
            }
            .foregroundStyle(S.fg)
            if live, let load {
                Text(load)
                    .foregroundStyle(S.dim)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            }
            if let feel {
                HStack(spacing: 0) {
                    FeelMark(feel, tight: true)
                    star("feel")
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
            }
            if pr {
                Text("PR")
                    .font(S.font(size: S.small - 3, weight: .black))
                    .foregroundStyle(S.onLive)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(S.live))
            }
        }
        .font(S.font(size: S.small, weight: .black))
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: S.cornerPill)
            .fill(S.fg.opacity(live ? 0.18 : open ? 0.22 : 0.10)))
        .animation(.easeOut(duration: 0.25), value: reps + (load ?? "") + (feel?.rawValue ?? ""))
    }

    @ViewBuilder private func star(_ field: String) -> some View {
        if starred.contains(field) {
            Text("*")
                .font(S.font(size: S.small, weight: .bold))
                .foregroundStyle(S.dim)
                .baselineOffset(-1)
        }
    }
}

/// A number and what it counts. Only used by the summary.
private struct Stat: View {
    let value: String
    let label: String
    init(_ value: String, _ label: String) { self.value = value; self.label = label }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(S.font(size: S.big, weight: .bold)).monospacedDigit()
            Text(label).font(S.font(size: S.small)).foregroundStyle(S.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Elapsed: View {
    let from: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(clock(max(0, Int(context.date.timeIntervalSince(from)))))
                .font(S.font(size: 64, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(S.live)
                // The same trim as `Countdown`: the two clocks are the same
                // object in two directions and must occupy the same band.
                .frame(height: 64)
        }
    }
}

private func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

// MARK: - Pieces

/// A full width square cell. The only interactive shape in the app.
private struct Cell: View {
    let title: String
    /// An SF Symbol beside the word, on the cells that do a thing. The list
    /// behind `...` is read rather than aimed at, so the mark is there to tell
    /// the lines apart at a glance, not to replace the word.
    var icon: String?
    var emphasis: Bool = false
    /// Throws work away. The only thing that changes colour in this app.
    var danger: Bool = false
    /// A SQUARE-ISH TILE, icon over word, for the `more` grid.
    var tile: Bool = false
    /// A small dim line above the title, on a tile.
    var caption: String? = nil
    let action: () -> Void

    init(_ title: String, icon: String? = nil, emphasis: Bool = false,
         danger: Bool = false, caption: String? = nil, tile: Bool = false,
         action: @escaping () -> Void) {
        self.caption = caption
        self.title = title
        self.icon = icon
        self.emphasis = emphasis
        self.danger = danger
        self.tile = tile
        self.action = action
    }

    var body: some View {
        if tile { tileBody } else { rowBody }
    }

    private var tileBody: some View {
        // ICON BESIDE THE WORD, 52 tall (2026-10-11): stacked, at 84, five of
        // them ran past the controls' fixed height. Three rows of these fit.
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(S.font(size: 18, weight: .bold))
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let caption {
                        Text(caption.uppercased())
                            .font(S.font(size: S.small - 3, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(S.dim)
                    }
                    Text(title)
                        .font(S.font(size: S.small, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: S.corner).fill(
                danger ? S.danger.opacity(0.20) : S.fg.opacity(0.10)))
            .frosted(S.corner)
        }
        .buttonStyle(.plain)
        .foregroundStyle(danger ? S.danger : S.fg)
    }

    private var rowBody: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(S.font(size: S.small))
                        .frame(width: 20)
                }
                Text(title)
                    .font(S.font(size: S.body,
                                  weight: emphasis || danger ? .bold : .regular))
            }
                .frame(maxWidth: .infinity)
                .padding(.vertical, S.gap)
                .background(Rectangle().fill(
                    danger ? S.danger.opacity(0.20) : S.fg.opacity(emphasis ? 0.22 : 0.08)))
                .frosted(0)
        }
        .buttonStyle(.plain)
        .foregroundStyle(danger ? S.danger : S.fg)
    }
}

/// Every rep count from 1 to 15. Five across, three down.
///
/// The HINT is the last set he actually did on this exercise, highlighted in
/// place. It replaced a target, which was an intention; this is a fact, and it
/// is the number he repeats most of the time.
private struct RepGrid: View {
    let hint: Int
    let pick: (Int) -> Void

    private var rows: [[Int]] {
        stride(from: 1, through: 15, by: 5).map { Array($0..<min($0 + 5, 16)) }
    }

    var body: some View {
        VStack(spacing: 1) {
            ForEach(rows, id: \.first) { row in
                HStack(spacing: 1) {
                    ForEach(row, id: \.self) { n in
                        Button { pick(n) } label: {
                            // CELLS SHARE THE HEIGHT THERE IS (2026-10-11): the
                            // controls are a fixed block now, and a grid with its
                            // own height ran 10pt past it and jumped the card.
                            Text("\(n)")
                                .font(S.font(size: S.body,
                                              weight: n == hint ? .bold : .regular))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(Rectangle()
                                    .fill(S.fg.opacity(n == hint ? 0.30 : 0.08)))
                                .frosted(0)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(S.fg)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }
}

/// HOW IT FELT, AS ONE ROW OF FIVE (2026-10-11 redesign): five full-width rows
/// were twice the controls' fixed height. Each tile is the tally the set will
/// carry, large, over its word, easiest on the left - the same order as the
/// scale - and the row shares whatever height the block has, like the rep grid.
private struct FeelGrid: View {
    let pick: (Feel) -> Void

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Feel.allCases, id: \.self) { feel in
                Button { pick(feel) } label: {
                    VStack(spacing: 10) {
                        FeelMark(feel, centred: true)
                            .scaleEffect(1.8)
                            .frame(height: 22)
                        Text(feel.rawValue)
                            .font(S.font(size: S.small, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Rectangle().fill(S.fg.opacity(0.08)))
                    .frosted(0)
                }
                .buttonStyle(.plain)
                .foregroundStyle(S.fg)
            }
        }
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: S.corner))
    }
}

/// THE PLATES, A SIDE: chips heaviest first over the bar they go on, in the
/// unit on screen, for the weight on the stepper NOW - a view of its own that
/// reads the store, so `-` and `+` under the open popover change it live.
/// `Stepper.plates`, tested on Linux.
struct PlatesPanel: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if let config = store.state.config {
            let kg = Shown.inKg(config.exercise.machine)
            let total = kg ? Stepper.kg(config.weight) : config.weight
            VStack(spacing: 10) {
                FirstTime("plates", FirstTime.text["plates"]!)
                    .frame(width: 260)
                Text("a side")
                    .font(S.font(size: S.small, weight: .bold))
                    .foregroundStyle(S.dim)
                if let load = Stepper.plates(total: total, kg: kg) {
                    HStack(spacing: 6) {
                        if load.side.isEmpty {
                            Text("just the bar")
                                .font(S.font(size: S.body, weight: .black))
                        }
                        ForEach(Array(load.side.enumerated()), id: \.offset) { _, plate in
                            Text(compactWeightText(plate))
                                .font(S.font(size: S.body, weight: .black))
                                .monospacedDigit()
                                .frame(minWidth: 40, minHeight: 40)
                                .padding(.horizontal, 4)
                                .background(RoundedRectangle(cornerRadius: S.cornerPill)
                                    .fill(S.fg.opacity(0.14)))
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: load.side)
                    Text("on a \(weightText(load.bar)) \(kg ? "kg" : "lb") bar")
                        .font(S.font(size: S.small, weight: .bold))
                        .foregroundStyle(S.dim)
                } else {
                    Text("not a plate weight")
                        .font(S.font(size: S.body, weight: .bold))
                }
            }
        }
    }
}

