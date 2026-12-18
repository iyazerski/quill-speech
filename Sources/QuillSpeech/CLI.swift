import FluidAudio
import Foundation

struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ reason: String) { errorDescription = reason }
}

@main
struct CLI {
  static func main() async {
    AppLogger.minimumLevel = .warning
    do {
      let args = CommandLine.arguments.dropFirst()
      switch args.first {
      case "install":
        try await ModelStore.install()
        print(#"{"installed":true}"#)
      case "status":
        print("{\"installed\":\(ModelStore.isInstalled())}")
      case "serve", "transcribe":
        guard ModelStore.isInstalled() else { throw Failure("Run quill-speech install first") }
        let models = try AsrModels.loadLocal(from: ModelStore.directory)
        let blankID = models.vocabulary.count
        guard blankID == 8198 else { throw Failure("Unexpected Ribbon vocabulary") }
        let asr = AsrManager(config: ASRConfig(tdtConfig: TdtConfig(blankId: blankID)))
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
}
