// swift-tools-version:6.4
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("ExistentialAny"),
    .treatAllWarnings(as: .error),
]

let mainActorSettings = strictSettings + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "LocalFlow",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "LocalFlow", targets: ["LocalFlow"])
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.12.4")
    ],
    targets: [
        .target(
            name: "LocalFlowCore",
            swiftSettings: strictSettings
        ),
        .target(
            name: "LocalFlowServices",
            dependencies: [
                "LocalFlowCore",
                .product(name: "FluidAudio", package: "FluidAudio"),
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "LocalFlowApp",
            dependencies: ["LocalFlowCore", "LocalFlowServices"],
            swiftSettings: mainActorSettings
        ),
        .executableTarget(
            name: "LocalFlow",
            dependencies: ["LocalFlowApp"],
            swiftSettings: mainActorSettings
        ),
        .testTarget(
            name: "LocalFlowCoreTests",
            dependencies: ["LocalFlowCore"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "LocalFlowServicesTests",
            dependencies: ["LocalFlowServices", "LocalFlowCore"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "LocalFlowAppTests",
            dependencies: ["LocalFlowApp", "LocalFlowCore"],
            swiftSettings: mainActorSettings
        ),
    ]
)
