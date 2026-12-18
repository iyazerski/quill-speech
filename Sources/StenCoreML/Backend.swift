import FluidAudio
import Foundation

private struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

// Rust owns a single blocking worker thread. Run Swift async work on the
// cooperative pool and only read the result after the semaphore signals.
private final class Completion<T: Sendable>: @unchecked Sendable {
  private let done = DispatchSemaphore(value: 0)
  private var result: Result<T, Error>?

  func wait(_ operation: @escaping @Sendable () async throws -> T) throws -> T {
    Task.detached {
      do {
        self.result = .success(try await operation())
      } catch {
        self.result = .failure(error)
      }
      self.done.signal()
    }
    done.wait()
    return try result!.get()
  }
}

@_cdecl("sten_load")
public func load(
  _ path: UnsafePointer<CChar>, _ failure: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
) -> UnsafeMutableRawPointer? {
  AppLogger.minimumLevel = .warning
  do {
    let directory = URL(filePath: String(cString: path))
    let manager = try Completion<AsrManager>().wait {
      let models = try AsrModels.loadLocal(from: directory)
      let blankID = models.vocabulary.count
      guard blankID == 8198 else { throw Failure("Unexpected Ribbon vocabulary") }
      let asr = AsrManager(config: ASRConfig(tdtConfig: TdtConfig(blankId: blankID)))
      try await asr.loadModels(models)
      return asr
    }
    return Unmanaged.passRetained(manager).toOpaque()
  } catch {
    failure.pointee = strdup(error.localizedDescription)
    return nil
  }
}

@_cdecl("sten_transcribe")
public func transcribe(
  _ handle: UnsafeMutableRawPointer, _ samples: UnsafePointer<Float>, _ count: Int,
  _ vocabulary: UnsafePointer<CChar>, _ failure: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
) -> UnsafeMutablePointer<CChar>? {
  let manager = Unmanaged<AsrManager>.fromOpaque(handle).takeUnretainedValue()
  let audio = Array(UnsafeBufferPointer(start: samples, count: count))
  do {
    let terms = try JSONDecoder().decode(
      [String].self, from: Data(String(cString: vocabulary).utf8))
    let text = try Completion<String>().wait {
      await manager.setCustomVocabulary(terms.map { CustomVocabularyTerm(text: $0) })
      var state = try TdtDecoderState()
      return try await manager.transcribe(audio, decoderState: &state).text
    }
    return strdup(text)
  } catch {
    failure.pointee = strdup(error.localizedDescription)
    return nil
  }
}

@_cdecl("sten_release")
public func release(_ handle: UnsafeMutableRawPointer) {
  Unmanaged<AsrManager>.fromOpaque(handle).release()
}
