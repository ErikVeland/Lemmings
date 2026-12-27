// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "LemmingsNativePort",
    platforms: [
        .macOS("12.3"),
        .iOS(.v16),
        .tvOS(.v16),
        .visionOS(.v2)
    ],
    products: [
        // Shared format, rendering, and simulation code.
        .library(name: "NxlvKit", targets: ["NxlvKit"]),
        .library(name: "LemmingsAudio", targets: ["LemmingsAudio"]),
        .library(name: "LemmingsGameArt", targets: ["LemmingsGameArt"]),
        .library(name: "LemmingsMobileCore", targets: ["LemmingsMobileCore"]),
        .library(name: "LemmingsDiorama", targets: ["LemmingsDiorama"]),
        // Stores and records that the Mac and iPad apps share.
        .library(name: "LemmingsAppCore", targets: ["LemmingsAppCore"]),
        .library(name: "LemmingsMobileUI", targets: ["LemmingsMobileUI"]),
        .library(name: "LemmingsTVCore", targets: ["LemmingsTVCore"]),
        .library(name: "LemmingsTVUI", targets: ["LemmingsTVUI"]),
        .executable(name: "LemmingsLocal", targets: ["LemmingsLocal"]),
        .executable(name: "LemmingsDataTool", targets: ["LemmingsDataTool"]),
        .executable(name: "LemmingsMobileBetaTool", targets: ["LemmingsMobileBetaTool"]),
        .executable(name: "LemmingsMobileMenuAudit", targets: ["LemmingsMobileMenuAudit"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.7.3")
    ],
    targets: [
        .target(name: "LemmingsDiorama"),
        .testTarget(name: "LemmingsDioramaTests", dependencies: ["LemmingsDiorama", "NxlvKit"]),
        .executableTarget(name: "LemmingsMobileMenuAudit", dependencies: ["LemmingsGameArt", "LemmingsMobileCore"],
                          path: "Tools/IOSMenuAudit",
                          swiftSettings: [.unsafeFlags(["-parse-as-library"])]),
        .target(
            name: "NxlvKit",
            path: "Sources/NxlvKit",
            resources: [.copy("Resources/Localization.bundle")]
        ),
        .target(
            name: "LemmingsAudio",
            dependencies: ["NxlvKit", "LemmingsAppCore"],
            path: "Sources/LemmingsAudio"
        ),
        .target(
            name: "LemmingsGameArt",
            dependencies: ["NxlvKit", "LemmingsAppCore", "LemmingsMobileCore", "LemmingsTVCore"],
            path: "Sources/LemmingsGameArt"
        ),
        .target(
            name: "LemmingsMobileCore",
            dependencies: ["LemmingsAppCore", "NxlvKit"],
            path: "Sources/LemmingsMobileCore"
        ),
        .target(
            name: "LemmingsAppCore",
            dependencies: ["NxlvKit"],
            path: "Sources/LemmingsAppCore"
        ),
        .target(
            name: "LemmingsMobileUI",
            dependencies: ["LemmingsAppCore", "LemmingsAudio", "LemmingsGameArt", "LemmingsMobileCore", "LemmingsTVCore", "NxlvKit"],
            path: "Sources/LemmingsMobileUI"
        ),
        .target(name: "LemmingsTVCore", dependencies: ["LemmingsAppCore", "LemmingsMobileCore", "NxlvKit"], path: "Sources/LemmingsTVCore"),
        .target(name: "LemmingsTVUI", dependencies: ["LemmingsAppCore", "LemmingsTVCore", "LemmingsMobileUI", "LemmingsMobileCore", "LemmingsGameArt", "LemmingsAudio", "NxlvKit"], path: "Sources/LemmingsTVUI"),
        .executableTarget(
            name: "LemmingsMobileBetaTool",
            dependencies: ["LemmingsMobileCore", "NxlvKit"],
            path: "Tools/IOSBeta/Validation"
        ),
        .executableTarget(
            name: "LemmingsLocal",
            dependencies: [
                "LemmingsMobileCore",
                "LemmingsAppCore",
                "LemmingsAudio",
                "LemmingsGameArt",
                "NxlvKit",
                .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS]))
            ],
            path: "Sources/LemmingsLocal"
        ),
        .executableTarget(
            name: "LemmingsDataTool",
            dependencies: ["NxlvKit"],
            path: "Sources/LemmingsDataTool"
        ),
        .testTarget(
            name: "NxlvKitTests",
            dependencies: ["NxlvKit"],
            path: "Tests/NxlvKitTests"
        ),
        .testTarget(
            name: "LemmingsLocalTests",
            dependencies: ["LemmingsAppCore", "LemmingsAudio", "LemmingsLocal", "LemmingsMobileCore", "NxlvKit"],
            path: "Tests/LemmingsLocalTests"
        ),
        .testTarget(
            name: "LemmingsAppCoreTests",
            dependencies: ["LemmingsAppCore", "NxlvKit"],
            path: "Tests/LemmingsAppCoreTests"
        ),
        .testTarget(
            name: "LemmingsMobileCoreTests",
            dependencies: ["LemmingsAppCore", "LemmingsMobileCore", "NxlvKit"],
            path: "Tests/LemmingsMobileCoreTests"
        ),
        .testTarget(
            name: "LemmingsMobileUITests",
            dependencies: ["LemmingsGameArt", "LemmingsMobileCore", "LemmingsMobileUI"],
            path: "Tests/LemmingsMobileUITests"
        ),
        .testTarget(
            name: "LemmingsTVCoreTests",
            dependencies: ["LemmingsTVCore", "LemmingsMobileCore"],
            path: "Tests/LemmingsTVCoreTests"
        )
    ]
)
