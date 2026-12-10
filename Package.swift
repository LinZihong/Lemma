// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Lemma",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Lemma",
            path: "Sources/Lemma",
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Onone"], .when(configuration: .debug))]
        )
    ]
)
