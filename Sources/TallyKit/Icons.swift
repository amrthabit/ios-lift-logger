import SwiftUI

/// AN SF SYMBOL PER MOVEMENT PATTERN - the fallback, not the main event.
///
/// The main event is `ExerciseArt`: an actual drawing of the exercise, machine
/// included, for the exercises that have one. This is
/// what the others get, and what anything unrecognised gets.
///
/// TABLER'S GLYPHS WERE HERE BRIEFLY AND ARE GONE. They drew the equipment
/// rather than the category - a barbell, a plate, a pull-up bar - which sounded
/// like the better answer and was not: he looked at both and said Apple's were
/// better. They are, at this size. Apple's are drawn by people who know what a
/// symbol has to survive at 22 points, and the app is full of system type they
/// sit beside.
///
/// WHAT THIS CANNOT DO, stated plainly: Apple's set covers workout CATEGORIES,
/// not equipment. There is no lat pulldown symbol, no leg press, no calf raise.
/// That gap is exactly what the drawings fill, which is why they lead and this
/// follows.
///
/// So this maps by MOVEMENT PATTERN rather than by machine, which is the honest
/// version of the idea. A press is a press whichever bench it happens on.
@MainActor
public enum Icons {
    /// THE SYMBOLS HE PICKED HIMSELF, keyed by lowercased exercise name, for
    /// the exercises he added. Written by the Store whenever the document
    /// changes; a registry rather than a parameter because five screens draw an
    /// icon from a name alone.
    public static var chosen: [String: String] = [:]
    /// And the DRAWINGS he picked, keyed the same way.
    public static var chosenArt: [String: String] = [:]

    /// What the app offers when he adds an exercise. A short list on purpose:
    /// Apple's set has no machines, so more of them would only be more ways to
    /// say the same few things.
    public static let pickable = [
        "figure.strengthtraining.traditional",
        "figure.strengthtraining.functional",
        "dumbbell.fill",
        "figure.play",
        "figure.rower",
        "figure.arms.open",
        "figure.cooldown",
        "figure.core.training",
        "figure.stair.stepper",
        "figure.flexibility",
        "figure.run",
        "figure.walk",
        "figure.indoor.cycle",
        "scalemass.fill",
    ]

    public static func symbol(for machine: String) -> String {
        let name = machine.lowercased()
        // HIS CHOICE BEATS THE GUESS, and only a symbol this build knows about:
        // a document written by a newer one could name anything, and an unknown
        // SF Symbol draws as nothing at all.
        if let picked = chosen[name], pickable.contains(picked) { return picked }

        // Pull, vertical: anything hanging from a bar.
        if name.contains("pull up") || name.contains("pull ups") || name.contains("pulldown") {
            return "figure.play"
        }
        // Pull, horizontal.
        if name.contains("row") { return "figure.rower" }
        // Hinge.
        if name.contains("rdl") || name.contains("deadlift") || name.contains("back extension") {
            return "figure.strengthtraining.functional"
        }
        // Squat pattern, and the leg machines that stand in for it.
        if name.contains("squat") || name.contains("leg press") || name.contains("leg extension") {
            return "figure.strengthtraining.traditional"
        }
        // Calves.
        if name.contains("calf") { return "figure.stair.stepper" }
        // Arms, isolated.
        if name.contains("curl") || name.contains("ext") { return "figure.arms.open" }
        // Delts.
        if name.contains("lateral") || name.contains("raise") || name.contains("flye") {
            return "figure.cooldown"
        }
        // Press, and dips with it: same pattern, same symbol.
        if name.contains("bench") || name.contains("incline") || name.contains("flat")
            || name.contains("dip") || name.contains("press") || name.contains("pushup") {
            return "dumbbell.fill"
        }
        // Anything unmapped. Deliberately generic rather than wrong.
        return "figure.strengthtraining.traditional"
    }
}

/// THE ICON FOR AN EXERCISE: its drawing where there is one, Apple's symbol
/// where there is not.
///
/// One view, because five screens draw an icon and the rule for which picture
/// they get should live in one place rather than five.
public struct ExerciseIcon: View {
    let machine: String
    let size: CGFloat

    public init(_ machine: String, size: CGFloat = 24) {
        self.machine = machine
        self.size = size
    }

    public var body: some View {
        // HIS PICK FIRST, then the curated mapping, then the symbol.
        if let picked = Icons.chosenArt[machine.lowercased()],
           ExerciseArt.drawing(for: picked) != nil {
            ArtView(machine: picked, size: size)
        } else if ExerciseArt.drawing(for: machine) != nil {
            ArtView(machine: machine, size: size)
        } else {
            Image(systemName: Icons.symbol(for: machine))
                .font(S.font(size: size * 0.78))
                .frame(width: size, height: size)
        }
    }
}

/// THE DRAWING OF AN EXERCISE, filled, at whatever size it is given.
///
/// FILLED EVEN-ODD, not stroked: the drawings carve their detail out as holes
/// in the ink rather than drawing lines, so a non-zero fill turns a figure into
/// a silhouette.
public struct ArtView: View {
    let machine: String
    let size: CGFloat

    public init(machine: String, size: CGFloat = 26) {
        self.machine = machine
        self.size = size
    }

    public var body: some View {
        if let drawing = ExerciseArt.drawing(for: machine) {
            ArtShape(drawing: drawing)
                .fill(style: FillStyle(eoFill: true))
                .frame(width: size, height: size)
        }
    }
}

struct ArtShape: Shape {
    let drawing: ExerciseArt.Drawing

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / drawing.width, rect.height / drawing.height)
        // Centred in whatever box it is given: the drawings are not square, and
        // the wide ones - the leg press, the leg curl - would sit on the left
        // edge otherwise.
        let dx = (rect.width - drawing.width * scale) / 2
        let dy = (rect.height - drawing.height * scale) / 2
        var path = Path()
        for shape in drawing.shapes where shape.count > 2 {
            path.addLines(shape.map { CGPoint(x: dx + $0.x * scale, y: dy + $0.y * scale) })
            path.closeSubpath()
        }
        return path
    }
}
