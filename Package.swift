// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "croquis",
    platforms: [.macOS(.v26)],
    targets: [
        // The marks, their drawing, and the working folder: no UI, tested on its own.
        .target(name: "CroquisCore"),
        // The app: the windows, the capture, the export.
        .executableTarget(name: "croquis", dependencies: ["CroquisCore"]),
        .testTarget(name: "CroquisCoreTests", dependencies: ["CroquisCore"]),
    ]
)
