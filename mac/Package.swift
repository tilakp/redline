// swift-tools-version:5.9
import PackageDescription

// Redline: a Markdown editor on NSTextView. Comments and tracked changes are CriticMarkup in the file.
let package = Package(
    name: "Redline",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Redline", path: "Sources/Redline"),
        .testTarget(name: "RedlineTests", dependencies: ["Redline"], path: "Tests/RedlineTests"),
    ]
)
