// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "AppsInDrive",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "AppsInDriveCore", path: "Sources/AppsInDriveCore"),
    .executableTarget(name: "AppsInDrive", dependencies: ["AppsInDriveCore"], path: "Sources/AppsInDrive"),
    .testTarget(name: "AppsInDriveCoreTests", dependencies: ["AppsInDriveCore"], path: "Tests/AppsInDriveCoreTests"),
  ],
  swiftLanguageModes: [.v5]
)
