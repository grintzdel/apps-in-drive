// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "AppsInDrive",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "AppsInDriveCore", path: "Sources/AppsInDriveCore"),
    .target(name: "AppsInDriveUI", dependencies: ["AppsInDriveCore"], path: "Sources/AppsInDriveUI"),
    .executableTarget(
      name: "AppsInDrive", dependencies: ["AppsInDriveCore", "AppsInDriveUI"], path: "Sources/AppsInDrive"),
    .testTarget(name: "AppsInDriveCoreTests", dependencies: ["AppsInDriveCore"], path: "Tests/AppsInDriveCoreTests"),
    .testTarget(name: "AppsInDriveUITests", dependencies: ["AppsInDriveUI", "AppsInDriveCore"], path: "Tests/AppsInDriveUITests"),
  ],
  swiftLanguageModes: [.v5]
)
