// swift-tools-version:5.9
import PackageDescription

// The native Redline: an NSTextView editor with no web view. It reads and writes the same files as the web editor.
let package = Package(
    name: "Redline",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Redline", path: "Sources/Redline"),
        .testTarget(name: "RedlineTests", dependencies: ["Redline"], path: "Tests/RedlineTests"),
    ]
)
