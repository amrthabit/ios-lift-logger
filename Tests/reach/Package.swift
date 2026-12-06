// swift-tools-version:5.9
// "AT LEAST N REPS" AND THE BATTERY, TESTED ON LINUX. Reach.swift is plain
// Foundation, so this package compiles that one file (a symlink, never a copy)
// and tests it, the way Tests/stepper tests the stepper.
//
//     swift test --package-path Tests/reach
import PackageDescription

let package = Package(
    name: "ReachTests",
    targets: [
        .target(name: "Reach"),
        .testTarget(name: "ReachTests", dependencies: ["Reach"]),
    ]
)
