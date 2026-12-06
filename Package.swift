// swift-tools-version: 6.2
// 6.2 rather than 6.0 because `.v26` does not exist in the 6.0 manifest API -
// the same gotcha teca's Package.swift already documents.

import PackageDescription

let package = Package(
    name: "Tally",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    // TWO products, which is TWO BUNDLES. `xtool.yml` names which is the app
    // and which is the extension.
    products: [
        .library(name: "Tally", targets: ["Tally"]),
        .library(name: "TallyWidget", targets: ["TallyWidget"]),
    ],
    targets: [
        // TallyKit STAYS even though there is only one bundle right now.
        //
        // The Live Activity widget was removed 2026-09-08 (see TM ticket: its
        // buttons need App Intents, which need Apple's macOS-only
        // `appintentsmetadataprocessor`, so they do nothing when built with
        // xtool on Linux). It is coming back, and teca's note on this is
        // explicit: retrofitting the split after the app target has grown is an
        // afternoon of moving files and chasing access levels. Keeping it costs
        // nothing and the widget target slots straight back in.
        // FONTS ARE A RESOURCE, not an asset catalog: `actool` is a macOS
        // binary, but a SwiftPM resource bundle is plain files, and CoreText
        // registers a TTF from a URL at launch. Archivo, SIL OFL (Fonts/OFL.txt).
        .target(name: "TallyKit", resources: [.copy("Fonts")]),
        .target(name: "Tally", dependencies: ["TallyKit"]),
        // The app and the widget are SEPARATE PROCESSES that never run at the
        // same time. The activity's attributes and its ContentState have to be
        // one type both compile against, or the widget cannot decode what the
        // app pushes - which is the reason `TallyKit` was kept split out while
        // there was only one bundle.
        .target(name: "TallyWidget", dependencies: ["TallyKit"]),
    ]
)
