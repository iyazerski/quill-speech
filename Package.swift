// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "quill-speech",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "quill-speech", targets: ["QuillSpeech"])],
  dependencies: [.package(path: ".build/FluidAudio", traits: [])],
  targets: [
    .executableTarget(
      name: "QuillSpeech",
      dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]
    )
  ]
)
