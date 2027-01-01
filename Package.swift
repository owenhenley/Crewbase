// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Crewbase",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "Crewbase", targets: ["Crewbase"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/nalexn/ViewInspector.git",
            .upToNextMinor(from: "0.10.5")
        ),
        .package(
            url: "https://github.com/pointfreeco/swift-snapshot-testing.git",
            .upToNextMinor(from: "1.19.7")
        ),
        .package(
            url: "https://github.com/weichsel/ZIPFoundation.git",
            .upToNextMajor(from: "0.9.9")
        ),
    ],
    targets: [
        .executableTarget(
            name: "Crewbase",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
                .unsafeFlags(["-Osize"], .when(configuration: .release)),
            ]
        ),
        .testTarget(
            name: "CrewbaseTests",
            dependencies: [
                "Crewbase",
                .product(name: "ViewInspector", package: "ViewInspector"),
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["UI/__Snapshots__"],
            resources: [.copy("Fixtures")],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ]
)
