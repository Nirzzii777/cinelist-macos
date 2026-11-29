// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CINELIST",
    defaultLocalization: "ru",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CineList", targets: ["CineList"]),
        .executable(name: "CineTools", targets: ["CineTools"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "CineCore", dependencies: ["CSQLite"], resources: [.process("Resources")]),
        .executableTarget(name: "CineList", dependencies: ["CineCore"], resources: [.process("Resources")]),
        .executableTarget(name: "CineTools", dependencies: ["CineCore"]),
        .testTarget(name: "CineCoreTests", dependencies: ["CineCore", "CSQLite"])
    ]
)
