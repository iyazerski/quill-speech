import CryptoKit
import Darwin
import Foundation

struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ reason: String) { errorDescription = reason }
}

enum Model {
  static let revision = "54e728bc1eaa755c71c825240fd751088f534d08"
  static let folder = "openwhispr-ribbon-1-clean-coreml"
  static let digest = "314ec54016f7e34c4ee6e9360b03312b1deb10dbd45a680384e0e22d24a07408"
  static let bytes = 555_989_755
  static let root: URL = {
    if let path = ProcessInfo.processInfo.environment["QUILL_MODEL_DIR"] {
      return URL(filePath: path, directoryHint: .isDirectory)
    }
    return URL.applicationSupportDirectory.appending(path: "Quill Speech/models")
  }()
  static let directory = root.appending(path: "\(folder)-\(revision)")

  struct Manifest: Decodable {
    struct Entry: Decodable {
      let path: String
      let size: Int
    }
    let files: [Entry]
  }

  // Detect missing or truncated files without hashing 635 MB on every cold start.
  static func isInstalled(at directory: URL = directory) -> Bool {
    let marker = directory.appending(path: ".sha256")
    guard (try? String(contentsOf: marker, encoding: .utf8)) == digest,
      let data = try? Data(contentsOf: directory.appending(path: "manifest.json")),
      let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
      !manifest.files.isEmpty
    else { return false }
    return manifest.files.allSatisfy { entry in
      let file = directory.appending(path: entry.path)
      return (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == entry.size
    }
  }

  static func install() async throws {
    let files = FileManager.default
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    let lock = open(root.appending(path: ".install.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard lock >= 0 else { throw Failure("Cannot open the shared model store") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX) == 0 else { throw Failure("Cannot lock the shared model store") }
    let stage = root.appending(path: ".install")
    if files.fileExists(atPath: stage.path) { try files.removeItem(at: stage) }
    if isInstalled() { return }
    try files.createDirectory(at: stage, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: stage) }

    let url = URL(
      string: "https://huggingface.co/OpenWhispr/ribbon-1/resolve/\(revision)/coreml/\(folder).zip")!
    let archive = stage.appending(path: "ribbon.zip")
    try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, Error>) in
      let delegate = Download(archive: archive, completion: completion)
      let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
      session.downloadTask(with: url).resume()
      session.finishTasksAndInvalidate()
    }
    let input = try FileHandle(forReadingFrom: archive)
    defer { try? input.close() }
    var hash = SHA256()
    while let block = try input.read(upToCount: 1 << 20) { hash.update(data: block) }
    guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest else {
      throw Failure("Ribbon download failed its SHA-256 check")
    }

    let unpack = Process()
    unpack.executableURL = URL(filePath: "/usr/bin/ditto")
    unpack.arguments = ["-x", "-k", archive.path, stage.path]
    try unpack.run()
    unpack.waitUntilExit()
    guard unpack.terminationStatus == 0 else { throw Failure("Could not unpack Ribbon") }
    let ready = stage.appending(path: folder)
    try digest.write(to: ready.appending(path: ".sha256"), atomically: true, encoding: .utf8)
    guard isInstalled(at: ready) else { throw Failure("Incomplete model installation") }

    if files.fileExists(atPath: directory.path) { try files.removeItem(at: directory) }
    try files.moveItem(at: ready, to: directory)
  }
}

private final class Download: NSObject, URLSessionDownloadDelegate {
  let archive: URL
  let completion: CheckedContinuation<Void, Error>

  init(archive: URL, completion: CheckedContinuation<Void, Error>) {
    self.archive = archive
    self.completion = completion
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    try? FileManager.default.moveItem(at: location, to: archive)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error {
      completion.resume(throwing: error)
    } else if (task.response as? HTTPURLResponse)?.statusCode == 200,
      FileManager.default.fileExists(atPath: archive.path)
    {
      completion.resume()
    } else {
      completion.resume(
        throwing: Failure("Could not save Ribbon. Check your connection and free space."))
    }
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didWriteData count: Int64, totalBytesWritten total: Int64,
    totalBytesExpectedToWrite expected: Int64
  ) {
    if total > Model.bytes {
      downloadTask.cancel()
      return
    }
    let percent = total * 100 / Int64(Model.bytes)
    if percent != (total - count) * 100 / Int64(Model.bytes) {
      print("{\"progress\":\(percent)}")
      fflush(nil)
    }
  }
}
