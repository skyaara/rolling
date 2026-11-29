// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "rolling",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "rolling", path: "Sources/rolling")
  ]
)
