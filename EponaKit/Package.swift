// swift-tools-version: 6.2
// EponaKit: everything in the business app that isn't UI (API client, models, formatting,
// offline queue, view models). It has no third-party dependencies and builds with
// `swift build` / `swift test` on a Mac, and as a dependency of the app target in Xcode.

import PackageDescription

let package = Package(
    name: "EponaKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "EponaKit", targets: ["EponaKit"]),
    ],
    targets: [
        .target(
            name: "EponaKit",
            path: "Sources/EponaKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "EponaKitTests",
            dependencies: ["EponaKit"],
            path: "Tests/EponaKitTests",
            exclude: ["Fixtures"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
