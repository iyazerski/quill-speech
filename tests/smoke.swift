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

func send(_ bytes: Data, _ vocabulary: [String]) throws -> [String: Any] {
  let header = try JSONSerialization.data(withJSONObject: [
    "bytes": bytes.count, "sampleRate": 16000, "vocabulary": vocabulary,
  ])
  var length = UInt32(header.count).bigEndian
  try input.fileHandleForWriting.write(contentsOf: Data(bytes: &length, count: 4) + header + bytes)
  return try line()
}

func pcm(_ name: String) throws -> Data {
  let file = try AVAudioFile(forReading: fixtures.appending(path: name))
  precondition(file.processingFormat.sampleRate == 16000)
  let buffer = AVAudioPCMBuffer(
    pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
  try file.read(into: buffer)
  let samples = UnsafeBufferPointer(
    start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
  return samples.map { Int16(clamping: Int($0 * 32768)) }.withUnsafeBytes { Data($0) }
}

let ready = try line()
precondition(ready["ready"] as? Int == 1)
let bad = try send(Data([0]), [])
precondition(bad["error"] != nil)
let english = try send(pcm("01-validation-request-21.4s.wav"), ["Codex"])
precondition((english["text"] as? String)?.contains("recordings") == true)
let spanish = try send(pcm("dral-es-002-3.34-3s-16k-mono.wav"), [])
precondition((spanish["text"] as? String)?.contains("quiero") == true)
try input.fileHandleForWriting.close()
child.waitUntilExit()
precondition(child.terminationStatus == 0)
print("Worker passed")
