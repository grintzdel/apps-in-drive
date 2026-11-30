// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "AppDrive",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "AppDriveCore", path: "Sources/AppDriveCore"),
    .executableTarget(name: "AppDrive", dependencies: ["AppDriveCore"], path: "Sources/AppDrive"),
    .testTarget(name: "AppDriveCoreTests", dependencies: ["AppDriveCore"], path: "Tests/AppDriveCoreTests"),
  ],
  swiftLanguageModes: [.v5]
)
