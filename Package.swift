// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Lyrenne",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool builds the app from the one library product
        .library(name: "Lyrenne", targets: ["Lyrenne"]),
    ],
    targets: [
        // Foundation only, so it builds and is checked on Linux too
        .target(name: "LyrenneCore"),
        // Fonts/: Plus Jakarta Sans (SIL OFL, see Fonts/OFL.txt), registered at launch
        .target(name: "Lyrenne", dependencies: ["LyrenneCore"], resources: [.copy("Resources/Fonts")]),
        // `swift run lyrenne-check`: live search -> stream -> lyrics check
        .executableTarget(name: "lyrenne-check", dependencies: ["LyrenneCore"]),
        // `swift test`: the rules of Mix and of counting plays, offline
        .testTarget(name: "LyrenneCoreTests", dependencies: ["LyrenneCore"]),
    ]
)
