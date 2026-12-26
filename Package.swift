// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "ArchiveDesk",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "ArchiveCore", targets: ["ArchiveCore"]),
        .executable(name: "ArchiveDesk", targets: ["ArchiveDesk"])
    ],
    targets: [
        .target(
            name: "ArchiveCore",
            path: "Sources/ArchiveCore"
        ),
        .executableTarget(
            name: "ArchiveDesk",
            dependencies: ["ArchiveCore"],
            path: "Sources/ArchiveDesk",
            resources: [
                .copy("Resources/MenuBarIcon.png"),
                .copy("Resources/MenuBarIcon-Active.png")
            ]
        ),
        .testTarget(
            name: "ArchiveCoreTests",
            dependencies: ["ArchiveCore"],
            path: "Tests/ArchiveCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
