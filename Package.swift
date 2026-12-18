// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Qlip",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Qlip",
            path: "Sources/Qlip",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
