// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac_openfan",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "fancurved", targets: ["fancurved"]),
        .executable(name: "fanctl", targets: ["fanctl"]),
        .executable(name: "mac_openfan", targets: ["mac_openfan"]),
    ],
    targets: [
        .target(
            name: "SMC",
            path: "Sources/SMC",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(name: "FanCurveCore", path: "Sources/FanCurveCore"),
        .executableTarget(
            name: "fancurved",
            dependencies: ["FanCurveCore", "SMC"],
            path: "Sources/fancurved"
        ),
        .executableTarget(
            name: "fanctl",
            dependencies: ["FanCurveCore", "SMC"],
            path: "Sources/fanctl"
        ),
        .executableTarget(
            name: "mac_openfan",
            dependencies: ["FanCurveCore"],
            path: "Sources/mac_openfan"
        ),
        .testTarget(
            name: "FanCurveCoreTests",
            dependencies: ["FanCurveCore"],
            path: "Tests/FanCurveCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
