// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "quill-speech",
  platforms: [.macOS(.v14)],
  dependencies: [.package(path: ".build/FluidAudio", traits: [])],
  targets: [
    .executableTarget(
      name: "quill-speech",
      dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
      path: "Sources"
    )
  ]
)
