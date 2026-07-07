// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "LiveTranslater",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "LiveTranslater",
            path: "Sources/LiveTranslater"
        ),
        .testTarget(
            name: "LiveTranslaterTests",
            dependencies: ["LiveTranslater"],
            path: "Tests/LiveTranslaterTests"
        )
    ]
)
