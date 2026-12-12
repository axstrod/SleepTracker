// swift-tools-version: 6.0
import PackageDescription

// SleepKit holds every calculation in the app (night building, stage resolution,
// sleep score, vitals, trends, insights, schedule adherence, Health export parsing and
// the iPhone motion estimate). It depends only on Foundation so it can be unit-tested
// with `swift test` without a simulator.
let package = Package(
    name: "SleepKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "SleepKit", targets: ["SleepKit"])
    ],
    targets: [
        .target(name: "SleepKit"),
        .testTarget(name: "SleepKitTests", dependencies: ["SleepKit"])
    ],
    swiftLanguageModes: [.v6]
)
