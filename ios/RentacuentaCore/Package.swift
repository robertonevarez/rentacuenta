// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "RentacuentaCore",
  defaultLocalization: "es",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "RentacuentaCore", targets: ["RentacuentaCore"])
  ],
  targets: [
    .target(name: "RentacuentaCore"),
    .testTarget(name: "RentacuentaCoreTests", dependencies: ["RentacuentaCore"]),
  ]
)
