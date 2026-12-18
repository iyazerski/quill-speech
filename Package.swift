// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "StenCoreML",
  platforms: [.macOS(.v14)],
  products: [.library(name: "StenCoreML", type: .static, targets: ["StenCoreML"])],
  dependencies: [.package(path: ".build/FluidAudio", traits: [])],
  targets: [
    .target(
      name: "StenCoreML",
      dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]
    )
  ]
)
