// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "sten",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "sten", targets: ["Sten"])],
  dependencies: [.package(path: ".build/FluidAudio", traits: [])],
  targets: [
    .executableTarget(
      name: "Sten",
      dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]
    )
  ]
)
