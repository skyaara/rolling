// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "rolling",
  platforms: [.macOS("15.0")],
  dependencies: [
    // In-app updates from the site's appcast, signed with Rolling's EdDSA key.
    .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
  ],
  targets: [
    .executableTarget(
      name: "rolling", dependencies: ["KokoroTTS", .product(name: "Sparkle", package: "Sparkle")], path: "Sources/rolling"),
    // Kokoro text to speech on Core ML (Neural Engine and GPU), vendored from
    // mattmireles/kokoro-coreml (Apache-2.0); see Vendor/KokoroCoreML/NOTICE.
    .target(name: "KokoroPipeline", path: "Vendor/KokoroCoreML/KokoroPipeline"),
    .target(
      name: "KokoroTTS", dependencies: ["KokoroPipeline", "NemoTextProcessing"],
      path: "Vendor/KokoroCoreML/KokoroTTS"),
    // NeMo text normalization ("$5" is "five dollars"), prebuilt: FluidInference/text-processing-rs v0.3.1.
    .binaryTarget(
      name: "NemoTextProcessing",
      url: "https://github.com/FluidInference/text-processing-rs/releases/download/v0.3.1/NemoTextProcessing.xcframework.zip",
      checksum: "5fa8c10d4ec26c1bb2413125f351a7222a4c68a23b74476680fbada7e26fc6aa"),
  ]
)
