import FluidAudio
import Foundation

@main
struct CLI {
  static func main() async {
    AppLogger.minimumLevel = .warning
    do {
      let args = CommandLine.arguments.dropFirst()
      switch args.first {
      case "install":
        try await Model.install()
        guard Model.installed else { throw Failure("Incomplete model installation") }
        fallthrough
      case "status":
        print(Model.installed ? #"{"installed":true}"# : #"{"installed":false}"#)
      case "serve", "transcribe":
        guard Model.installed else { throw Failure("Run quill-speech install first") }
        let models = try AsrModels.loadLocal(from: Model.directory)
        guard models.vocabulary.count == 8198 else { throw Failure("Unexpected Ribbon vocabulary") }
        let asr = AsrManager(config: ASRConfig(tdtConfig: TdtConfig(blankId: 8198)))
        try await asr.loadModels(models)
        if args.first == "serve" {
          try await serve(asr)
        } else {
          guard let path = args.dropFirst().first else { throw Failure("Missing audio file") }
          await asr.setCustomVocabulary(args.dropFirst(2).map { CustomVocabularyTerm(text: $0) })
          var state = try TdtDecoderState()
          let result = try await asr.transcribe(URL(filePath: path), decoderState: &state)
          print(result.text)
        }
      default:
        throw Failure("Usage: quill-speech install | status | serve | transcribe FILE [TERM ...]")
      }
    } catch {
      FileHandle.standardError.write(Data("quill-speech: \(error.localizedDescription)\n".utf8))
      exit(1)
    }
  }

  struct Request: Decodable {
    let bytes: Int
    let sampleRate: Int?
    let vocabulary: [String]
  }

  static func serve(_ asr: AsrManager) async throws {
    let input = FileHandle.standardInput
    let output = FileHandle.standardOutput
    try output.write(contentsOf: Data("{\"ready\":1}\n".utf8))
    while let size = try input.read(upToCount: 4) {
      let length = try (size + input.exactly(4 - size.count)).reduce(0) { $0 * 256 + Int($1) }
      guard (1...65536).contains(length) else { throw Failure("Invalid header size") }
      let request = try JSONDecoder().decode(Request.self, from: input.exactly(length))
      guard (1...32 * 1024 * 1024).contains(request.bytes) else {
        throw Failure("Invalid audio size")
      }
      let audio = try input.exactly(request.bytes)
      let reply: [String: String]
      do {
        let samples = try await decode(audio, rate: request.sampleRate)
        await asr.setCustomVocabulary(request.vocabulary.map { CustomVocabularyTerm(text: $0) })
        var state = try TdtDecoderState()
        let result = try await asr.transcribe(samples, decoderState: &state)
        reply = ["text": result.text]
      } catch {
        reply = ["error": error.localizedDescription]
      }
      await asr.setCustomVocabulary([])
      try output.write(contentsOf: JSONEncoder().encode(reply) + Data([10]))
    }
  }
}

extension FileHandle {
  fileprivate func exactly(_ count: Int) throws -> Data {
    var result = Data()
    while result.count < count {
      guard let part = try read(upToCount: count - result.count) else {
        throw Failure("Truncated input")
      }
      result.append(part)
    }
    return result
  }
}
