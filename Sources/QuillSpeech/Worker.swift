import FluidAudio
import Foundation

private struct Request: Decodable {
  let bytes: Int
  let sampleRate: Int?
  let vocabulary: [String]
}

func serve(_ asr: AsrManager) async throws {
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

extension FileHandle {
  fileprivate func exactly(_ count: Int) throws -> Data {
    var result = Data(capacity: count)
    while result.count < count {
      guard let part = try read(upToCount: min(64 * 1024, count - result.count)) else {
        throw Failure("Truncated input")
      }
      result.append(part)
    }
    return result
  }
}
