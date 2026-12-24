// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "CheckFavorites",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup", revision: "8d6ad267714cac3ae747cefdd21f7a6665006e1f")
    ],
    targets: [.executableTarget(name: "CheckFavorites", dependencies: ["SwiftSoup"], path: "Sources")]
)
