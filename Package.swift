// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Lintel",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Lintel",
            path: "Sources/Lintel"
        )
    ]
)
