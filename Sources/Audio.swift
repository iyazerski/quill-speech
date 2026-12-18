@preconcurrency import AVFoundation
import FluidAudio
import Foundation

func decode(_ audio: Data, rate: Int?) async throws -> [Float] {
  if let rate {
    guard (8000...192000).contains(rate), audio.count.isMultiple(of: 2), audio.count <= 600 * rate
    else {
      throw Failure("Expected at most five minutes of mono signed 16-bit PCM")
    }
    let samples = audio.withUnsafeBytes { bytes in
      bytes.bindMemory(to: Int16.self).map { Float($0) / 32768 }
    }
    return try AudioConverter().resample(samples, from: Double(rate))
  }
  guard audio.count >= 12, audio[4..<8] == Data("ftyp".utf8) else {
    throw Failure("Expected an MPEG-4 recording")
  }
  return try await MPEG4(audio).samples()
}

// Serve MediaRecorder's fragmented MP4 from RAM. Never give the reader a phone-supplied path.
private final class MPEG4: NSObject, AVAssetResourceLoaderDelegate, Sendable {
  let data: Data
  init(_ data: Data) { self.data = data }

  func resourceLoader(
    _ loader: AVAssetResourceLoader,
    shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
  ) -> Bool {
    request.contentInformationRequest?.contentType = "public.mpeg-4"
    request.contentInformationRequest?.contentLength = Int64(data.count)
    request.contentInformationRequest?.isByteRangeAccessSupported = true
    if let range = request.dataRequest {
      let start = Int(range.currentOffset)
      guard (0...data.count).contains(start) else { return false }
      let size = min(range.requestedLength, data.count - start)
      range.respond(with: data[start..<(start + size)])
    }
    request.finishLoading()
    return true
  }

  func samples() async throws -> [Float] {
    let url = URL(string: "quill://memory/recording.mp4")!
    let asset = AVURLAsset(
      url: url,
      options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue]
    )
    asset.resourceLoader.setDelegate(self, queue: DispatchQueue(label: "quill.mp4"))
    defer { asset.resourceLoader.setDelegate(nil, queue: nil) }
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
      throw Failure("No recorded audio")
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true, AVNumberOfChannelsKey: 1, AVSampleRateKey: 16000,
      ])
    reader.add(output)
    guard reader.startReading() else { throw Failure("Cannot read recording") }
    defer { reader.cancelReading() }
    var result = [Float]()
    while let sample = output.copyNextSampleBuffer() {
      guard let block = sample.dataBuffer else { throw Failure("Missing audio data") }
      let old = result.count
      let count = block.dataLength
      guard count > 0, count.isMultiple(of: 4), old + count / 4 <= 16_000 * 300 else {
        throw Failure("Recording exceeds five minutes")
      }
      result.append(contentsOf: repeatElement(0, count: count / 4))
      try result.withUnsafeMutableBytes { bytes in
        guard
          CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: count,
            destination: bytes.baseAddress!.advanced(by: old * 4)) == noErr
        else {
          throw Failure("Could not decode recording")
        }
      }
    }
    guard reader.status == .completed, !result.isEmpty else {
      throw Failure("Incomplete recording")
    }
    return result
  }
}
