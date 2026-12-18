import AVFoundation
import Foundation

let binary = URL(filePath: ".build/release/quill-speech")
let fixtures = URL(
  filePath: ".build/FluidAudio/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures")
let child = Process()
child.executableURL = binary
child.arguments = ["serve"]
let input = Pipe()
let output = Pipe()
child.standardInput = input
child.standardOutput = output
try child.run()

func line() throws -> [String: Any] {
  var data = Data()
  while let b = try output.fileHandleForReading.read(upToCount: 1)?.first {
    if b == 10 { break }
    data.append(b)
  }
  return try JSONSerialization.jsonObject(with: data) as! [String: Any]
}

func send(_ bytes: Data, rate: Int?, vocabulary: [String] = []) throws -> [String: Any] {
  var fields: [String: Any] = ["bytes": bytes.count, "vocabulary": vocabulary]
  fields["sampleRate"] = rate
  let header = try JSONSerialization.data(withJSONObject: fields)
  var length = UInt32(header.count).bigEndian
  try input.fileHandleForWriting.write(contentsOf: Data(bytes: &length, count: 4) + header + bytes)
  return try line()
}

func recording(_ name: String) throws -> AVAudioPCMBuffer {
  let file = try AVAudioFile(forReading: fixtures.appending(path: name))
  precondition(file.processingFormat.sampleRate == 16000)
  let buffer = AVAudioPCMBuffer(
    pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
  try file.read(into: buffer)
  return buffer
}

func pcm(_ buffer: AVAudioPCMBuffer) -> Data {
  let samples = UnsafeBufferPointer(
    start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
  return samples.map { Int16(clamping: Int($0 * 32768)) }.withUnsafeBytes { Data($0) }
}

func aac(_ buffer: AVAudioPCMBuffer) throws -> Data {
  let url = URL.temporaryDirectory.appending(path: "\(UUID()).m4a")
  defer { try? FileManager.default.removeItem(at: url) }
  let settings: [String: Any] = [
    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
  ]
  try AVAudioFile(forWriting: url, settings: settings).write(from: buffer)
  return try Data(contentsOf: url)
}

let ready = try line()
precondition(ready["ready"] as? Int == 1)
let bad = try send(Data([0]), rate: 16000)
precondition(bad["error"] != nil)
let english = try send(
  pcm(recording("01-validation-request-21.4s.wav")), rate: 16000, vocabulary: ["Codex"])
precondition((english["text"] as? String)?.contains("recordings") == true)
let spanish = try send(aac(recording("dral-es-002-3.34-3s-16k-mono.wav")), rate: nil)
precondition((spanish["text"] as? String)?.contains("quiero") == true)
try input.fileHandleForWriting.close()
child.waitUntilExit()
precondition(child.terminationStatus == 0)
print("Worker passed")
