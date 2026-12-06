import SwiftUI
import TallyKit

/// FIRST RUN (his ask, 2026-10-11): "ask them to set up their weight and gym,
/// ask them what their next session is - ppl? - then ask them to select a
/// preset or edit it, then ask them to continue when they're ready at the gym;
/// at the gym we show them how to do it on the job."
///
/// Six steps, one question each, in the session screen's language: the content
/// large at the top, the one way forward a `BigButton` at the bottom, `back`
/// beside it. Every answer goes straight into the store the idle screen reads,
/// so finishing the tour leaves the app exactly as if he had set it up there.
///
/// The last step does not end with a lesson. It starts the session, and the
/// first session coaches itself (`Coach`), one line per step, at the moment the
/// step happens - the only time an explanation is not something to read.
///
/// Shown when there is no session in the log and the tour has not been done;
/// Info > about can replay it.
struct Onboarding: View {
    @EnvironmentObject private var store: Store
    /// Called when the tour is over, with whether a session was started.
    let done: (_ started: Bool) -> Void

    enum Step: Int, CaseIterable { case welcome, weight, gym, split, day, buzz, ready }
    @State private var step: Step = .welcome
    @State private var weight = ""
    @State private var kg = false
    @State private var gym = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: S.gap) {
            // WHERE IN THE TOUR: dots, as the session deck has.
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule()
                        .fill(s.rawValue <= step.rawValue ? S.live : S.fg.opacity(0.2))
                        .frame(height: 4)
                }
            }
            .padding(.top, 4)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .leading).combined(with: .opacity)))
            buttons
        }
        .animation(.easeInOut(duration: 0.25), value: step)
    }

    // MARK: - The steps

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            page("tally", "Log every set in a couple of taps, and see how far each weight has in you while you rest.") {
                // THE MARK, large, filling what was an empty black page: the
                // app's tally - four strokes and the strike - drawn here rather
                // than as an image, in the app's own white and green.
                TallyMark()
                    .frame(width: 200, height: 150)
                    .frame(maxWidth: .infinity)
                    .padding(.top, S.gap * 3)
            }
        case .weight:
            page("your weight", "Pull-ups, dips and push-ups lift you, so they need it. You can change it any time from more.") {
                // CENTRED, number over unit (2026-10-11): side by side they
                // floated apart with nothing lined up. The number is the
                // session screen's giant weight; the cursor is the live green.
                VStack(spacing: S.gap) {
                    TextField("174", text: $weight)
                        .keyboardType(.decimalPad)
                        .focused($typing)
                        .multilineTextAlignment(.center)
                        .font(S.font(size: S.hero, weight: .black))
                        .monospacedDigit()
                        .tint(S.live)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    unitToggle
                }
                .frame(maxWidth: .infinity)
            }
        case .gym:
            page("your gym", "Machines differ between gyms, so each one keeps its own numbers. Add more later.") {
                TextField("Gym", text: $gym)
                    .focused($typing)
                    .font(S.font(size: S.body + 10, weight: .black))
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(0.08)))
            }
        case .split:
            page("next session", "Push, pull, legs: the simplest split there is. Which one is next?") {
                VStack(spacing: 8) {
                    splitTile(.push, "chest, shoulders, triceps")
                    splitTile(.pull, "back, biceps")
                    splitTile(.legs, "quads, hamstrings, glutes, calves")
                }
            }
        case .day:
            page("the day", "A short first day, weights first. Tap one to switch it on or off, drag the handle to reorder. It learns your weights as you go.") {
                PlanList(rows: store.planRows,
                         toggle: { store.apply(.toggleExercise($0)) },
                         move: { store.apply(.moveExercise(from: $0, to: $1)) })
            }
        case .buzz:
            // THE NOTIFICATION, ASKED FOR WITH ITS REASON (his ask, 2026-10-11).
            // One use: a buzz when rest is done, so the phone can stay in a
            // pocket. "not now" is a real answer: the app then never asks on
            // its own, and Info > guide can turn it on later.
            page("a buzz when ready", "While you rest, tally works out when this weight will have your target reps in it again, and buzzes you then - so the phone can stay in your pocket. It is the only notification tally sends.") {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 72, weight: .bold))
                    .foregroundStyle(S.live)
                    .frame(maxWidth: .infinity)
                    .padding(.top, S.gap * 3)
            }
        case .ready:
            page("at the gym?", "Start when you are there. The first session shows you each step as you reach it.") {
                EmptyView()
            }
        }
    }

    /// One step: a large title, a sentence under it, then whatever it asks.
    private func page<Body: View>(_ title: String, _ line: String,
                                  @ViewBuilder _ body: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: S.gap * 1.5) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(S.font(size: S.title, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(line)
                    .font(S.font(size: S.body))
                    .foregroundStyle(S.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            body()
        }
    }

    private var unitToggle: some View {
        HStack(spacing: 0) {
            ForEach(["lb", "kg"], id: \.self) { unit in
                let on = (unit == "kg") == kg
                Text(unit)
                    .font(S.font(size: S.body, weight: on ? .black : .regular))
                    .foregroundStyle(on ? S.fg : S.dim)
                    .frame(width: 72, height: 40)
                    .background(RoundedRectangle(cornerRadius: S.cornerSmall)
                        .fill(on ? S.fg.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                    .onTapGesture { kg = unit == "kg" }
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: S.cornerStrip).fill(S.fg.opacity(0.08)))
    }

    private func splitTile(_ split: Split, _ muscles: String) -> some View {
        let on = store.currentSplit == split
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(split.rawValue)
                    .font(S.font(size: S.body + 6, weight: .black))
                Text(muscles)
                    .font(S.font(size: S.small))
                    .foregroundStyle(S.dim)
            }
            Spacer()
            if on {
                Image(systemName: "checkmark")
                    .font(S.font(size: S.body, weight: .black))
                    .foregroundStyle(S.live)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(S.fg.opacity(on ? 0.16 : 0.07)))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) { store.apply(.pickSplit(split)) }
        }
    }

    // MARK: - The way forward

    @ViewBuilder private var buttons: some View {
        if step == .buzz {
            HStack(spacing: 8) {
                BigButton("not now", icon: "bell.slash", compact: true) {
                    Store.declineBuzz()
                    go(1)
                }
                .frame(width: 140)
                BigButton("allow", icon: "bell", compact: true, primary: true) {
                    Store.askForBuzz { _ in }
                    go(1)
                }
            }
        } else if step == .ready {
            VStack(spacing: 8) {
                BigButton("I'm at the gym", icon: "play.fill", primary: true) { done(true) }
                HStack(spacing: 8) {
                    BigButton("back", icon: "chevron.left", compact: true) { go(-1) }
                    BigButton("later", icon: "clock", compact: true) { done(false) }
                }
            }
        } else {
            HStack(spacing: 8) {
                // ONE HEIGHT for both (2026-10-11): back was the compact
                // button beside a full one, and the pair did not line up.
                if step != .welcome {
                    BigButton("back", icon: "chevron.left", compact: true) { go(-1) }
                        .frame(width: 120)
                }
                BigButton(step == .welcome ? "get started" : "next", icon: "arrow.right",
                          compact: true, primary: true) { next() }
                    .opacity(canGoOn ? 1 : 0.4)
                    .allowsHitTesting(canGoOn)
            }
        }
    }

    /// The weight must read as a bodyweight; everything else can go on as is.
    private var canGoOn: Bool {
        switch step {
        case .weight:
            let n = Double(weight.replacingOccurrences(of: ",", with: ".")) ?? 0
            return kg ? (25...300).contains(n) : (55...660).contains(n)
        default: return true
        }
    }

    private func next() {
        switch step {
        case .weight:
            _ = store.setBodyweight(weight + (kg ? " kg" : ""))
            typing = false
        case .gym:
            let name = gym.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                store.addGym(name)   // selects it, too
            }
            typing = false
        default:
            break
        }
        // Keyboard down first, then the next step: the field leaving with the
        // keyboard still up dropped it without its slide.
        if step == .weight || step == .gym {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(280))
                go(1)
            }
        } else {
            go(1)
        }
    }

    private func go(_ by: Int) {
        if by < 0, typing {
            typing = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(280))
                go(by)
            }
            return
        }
        guard let to = Step(rawValue: step.rawValue + by) else { return }
        // AN EASY FIRST DAY, weighted lifts first, each time the day is shown
        // (the split may have changed on the step before).
        if to == .day { store.easeFirstDay() }
        step = to
        if to == .weight || to == .gym { typing = true }
    }
}

/// THE FIRST SESSION COACHES ITSELF: one line, above the card's set row,
/// saying what the controls are for at the moment they appear. Only while
/// `coaching` is on - from the tour's "I'm at the gym" to the end of that
/// session. A tap on the line puts that line away.
///
/// THE REST IS TAUGHT IN ORDER (his ask, 2026-10-11): tap the battery, and
/// only once he has, tap the clock for the curve; only after that, keep
/// logging sets of this exercise and swipe the card when done. Each gate is a
/// flag the battery, the clock and the deck set when used (`Coach.key`).
struct Coach: View {
    @EnvironmentObject private var store: Store
    /// A feature open over the session right now (`more`, the day page), whose
    /// first-time line comes before the step's.
    var context: String? = nil
    @State private var dismissed: Set<String> = []
    @AppStorage(Coach.key("battery")) private var tappedBattery = false
    @AppStorage(Coach.key("clock")) private var tappedClock = false
    @AppStorage(Coach.key("swiped")) private var swiped = false

    static func key(_ step: String) -> String { "coach." + step }
    /// Marks a taught step as done; called by the control itself.
    static func did(_ step: String) { UserDefaults.standard.set(true, forKey: key(step)) }
    /// A new tour, so every step is taught again.
    /// EVERY TIP, FROM THE START: the session steps, the rest's three gates
    /// and each feature's first-time line (Info > guide's replay).
    static func reset() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("coach.") {
            UserDefaults.standard.set(false, forKey: key)
        }
    }

    /// EACH LINE ONCE (his report, 2026-10-11: the guide kept showing after
    /// the first set). The per-step lines - set the weight, end set, reps, feel,
    /// bodyweight - repeated on every set of the session. Now a line is marked
    /// seen when its step is left, and never shown again.
    static let lines = ["start", "bodyweight", "lifting", "count", "feel"]

    var body: some View {
        if let context, let text = FirstTime.text[context] {
            FirstTime(context, text)
        } else if let (step, line) = current, !dismissed.contains(line) {
            CoachCard(text: line) {
                withAnimation(.easeOut(duration: 0.2)) { _ = dismissed.insert(line) }
            }
            .id(line)
            // Seen once its step is left.
            .onDisappear { if Coach.lines.contains(step) { Coach.did(step) } }
        }
    }

    /// The line for the step on screen, with its key; nil once seen.
    private var current: (String, String)? {
        guard let line else { return nil }
        let step = stepKey
        if Coach.lines.contains(step), UserDefaults.standard.bool(forKey: Coach.key(step)) {
            return nil
        }
        return (step, line)
    }

    private var stepKey: String {
        switch store.state {
        case .ready(let config, let since):
            if since == nil { return config.unit == .bodyweight ? "bodyweight" : "start" }
            return "rest"
        case .lifting: return "lifting"
        case .count: return "count"
        case .feel: return "feel"
        default: return ""
        }
    }

    private var line: String? {
        switch store.state {
        case .ready(let config, let since):
            if since == nil {
                return config.unit == .bodyweight
                    ? "Bodyweight: you are the weight, so there is nothing to load. The stepper adds weight on top (a belt, a vest), or below zero takes it off for an assisted machine. Tap start set as you begin."
                    : "Set the weight with - and +, then tap start set as you begin the set."
            }
            if !tappedBattery {
                return "Resting. Tap the battery, left of the weight."
            }
            if !tappedClock {
                return "That is your target. The battery counts the reps this weight has in you right now, and turns green when you reach the target. Now tap the clock, right of the weight."
            }
            if !swiped {
                return "The curve is your reps coming back as you rest. Keep logging sets of this exercise; when you are done with it, swipe the card to the next one."
            }
            return nil
        case .lifting:
            return "Lifting. Tap end set the moment you rack it."
        case .count:
            return "How many reps did you get?"
        case .feel:
            return """
            How hard was it?
            too easy: a warm-up
            easy: about 3 more clean reps in you
            medium: 1 more, barely
            heavy: no clean rep left
            failure: the last rep failed - the ones a spotter saves
            """
        default:
            return nil
        }
    }
}

/// The app's mark: four uprights and a strike, as `tools/icon.py` draws the
/// icon - white strokes, the strike in the live green.
private struct TallyMark: View {
    var body: some View {
        Canvas { context, size in
            let stroke = size.width / 11
            let gap = (size.width - stroke * 2) / 3
            var marks = Path()
            for i in 0..<4 {
                let x = stroke + gap * CGFloat(i)
                marks.move(to: CGPoint(x: x, y: stroke))
                marks.addLine(to: CGPoint(x: x, y: size.height - stroke))
            }
            context.stroke(marks, with: .color(S.fg),
                           style: StrokeStyle(lineWidth: stroke, lineCap: .round))
            var strike = Path()
            strike.move(to: CGPoint(x: 0, y: size.height * 0.78))
            strike.addLine(to: CGPoint(x: size.width, y: size.height * 0.22))
            context.stroke(strike, with: .color(S.live),
                           style: StrokeStyle(lineWidth: stroke, lineCap: .round))
        }
    }
}

/// THE TIP'S LOOK: a hand, a line, an x, on the thin material.
struct CoachCard: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.point.down.fill")
                .foregroundStyle(S.live)
            Text(text)
                .font(S.font(size: S.small + 1, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "xmark")
                .font(S.font(size: S.small - 2, weight: .black))
                .foregroundStyle(S.dim)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: S.corner).fill(.ultraThinMaterial))
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .transition(.opacity)
    }
}

/// THE FIRST TIME A FEATURE OPENS, ONE LINE ON IT (his ask, 2026-10-11: "if
/// the user clicks something they haven't clicked before, we onboard them on
/// it"). Shown until it is put away or the feature closes, then never again;
/// Info > guide's replay brings every one back.
struct FirstTime: View {
    let text: String
    @AppStorage private var seen: Bool

    init(_ key: String, _ text: String) {
        self.text = text
        _seen = AppStorage(wrappedValue: false, Coach.key("hint." + key))
    }

    var body: some View {
        if !seen {
            CoachCard(text: text) { withAnimation(.easeOut(duration: 0.2)) { seen = true } }
                .onDisappear { seen = true }
        }
    }

    /// Every feature's line, in one place so they read as one voice.
    static let text: [String: String] = [
        "idle": "This is your next day. Tap an exercise to switch it off, drag the handle to reorder, then start when you are at the gym.",
        "idleMore": "Recents, your bodyweight, your gyms, the log as a file, and the guide.",
        "gyms": "Each gym keeps its own numbers, because machines differ. Tap one to train there; rename any, remove one with no sessions.",
        "bodyweight": "Pull-ups, dips and push-ups lift you, so they need this. Every session from now on carries it.",
        "recents": "Every day you trained, green; a rest day is light green. Tap a day to read it.",
        "plan": "The whole day: drag to reorder, tap to switch off what has not happened yet. Done ones show their sets.",
        "panel": "Everything the log knows about this lift: last time, every weight and rep you have hit, and what the model says you could.",
        "sessionMore": "Swap a taken machine, change the plan, or end or discard the day.",
        "day": "The day so far. The big button ends the session here.",
        "plates": "The plates for each side of the bar. Change the weight with - and +; this follows.",
    ]
}

