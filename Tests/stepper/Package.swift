// swift-tools-version:5.9
// THE STEPPER, TESTED ON LINUX. The app's targets import SwiftUI and cannot
// build here; Stepper.swift is plain Foundation, so this package compiles that
// one file (a symlink, never a copy) and tests it.
//
//     swift test --package-path Tests/stepper
import PackageDescription

let package = Package(
    name: "StepperTests",
    targets: [
        .target(name: "Stepper"),
        .testTarget(name: "StepperTests", dependencies: ["Stepper"]),
    ]
)
