import SwiftUI
import TallyKit

/// The whole app entry point.
///
/// There is no AppDelegate and no notification plumbing at all. This app sends
/// ZERO notifications, and as of 2026-09-08 it has no Live Activity either -
/// its buttons needed App Intents, which xtool cannot generate metadata for on
/// Linux. The app is the whole surface for now.
@main
struct TallyApp: App {
    /// The SHARED store. Only one thing writes to it today, but the widget is
    /// coming back and its intents run in this same process, so the screen has
    /// to be looking at the shared instance rather than a private one.
    @StateObject private var store = Store.shared
    /// Live design values from the laptop; does nothing outside DEBUG.
    @StateObject private var tokens = TokenWatch()

    init() {
        Fonts.register()
    }

    var body: some Scene {
        WindowGroup {
            ContentView().floatingHost().environmentObject(store)
                // A NEW VERSION OF THE TOKENS REDRAWS EVERYTHING. Screens read
                // `S` while they draw, so a fresh identity is the whole of
                // "apply". View state below this resets with it, which is the
                // price of a design loop and costs nothing in a release build,
                // where the version never moves.
                .id(tokens.version)
                .onAppear { tokens.start() }
                // DARK, ALWAYS. The app paints its own black, but materials
                // and system sheets follow the phone's setting - and a light
                // frosted button over a black screen is a white slab.
                .preferredColorScheme(.dark)
        }
    }
}
