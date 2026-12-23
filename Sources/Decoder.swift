import Foundation

// A private, length-prefixed pipe. Only one request can be outstanding on the history queue.
extension FileHandle {
  fileprivate func exact(_ count: Int) throws -> Data {
    var result = Data()
    result.reserveCapacity(count)
    while result.count < count {
      guard let chunk = try read(upToCount: count - result.count), !chunk.isEmpty else {
        throw Failure.invalid
      }
      result.append(chunk)
    }
    return result
  }

  fileprivate func receive(limit: Int) throws -> Data {
    let n = try exact(4).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
    guard n <= limit else { throw Failure.limit }
    return try exact(n)
  }

  fileprivate func send(_ bytes: Data) throws {
    try withUnsafeBytes(of: UInt32(bytes.count)) { try write(contentsOf: Data($0)) }
    try write(contentsOf: bytes)
  }
}

private struct Preview: Codable {
  let title: String
  let bytes: Data
}

// Runs before NSApplication is initialized. EOF on parent exit also ends the decoder.
func decodeStream() {
  do {
    while true {
      try autoreleasepool {
        let bytes = try FileHandle.standardInput.receive(limit: 20 * 1_048_576)
        guard let (title, png) = try? thumbnail(bytes) else {
          try FileHandle.standardOutput.send(Data())
          return
        }
        let encoded = try PropertyListEncoder().encode(Preview(title: title, bytes: png))
        try FileHandle.standardOutput.send(encoded)
      }
    }
  } catch { return }
}

final class Decoder {
  private var process: Process?
  private var input: FileHandle?
  private var output: FileHandle?
  private var idle: DispatchWorkItem?

  private func start() throws {
    guard let url = Bundle.main.executableURL else { throw Failure.invalid }
    let child = Process()
    let toChild = Pipe()
    let fromChild = Pipe()
    child.executableURL = url
    child.arguments = ["--decode-stream"]
    child.standardInput = toChild
    child.standardOutput = fromChild
    child.standardError = FileHandle.nullDevice
    _ = fcntl(toChild.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try child.run()
    process = child
    input = toChild.fileHandleForWriting
    output = fromChild.fileHandleForReading
  }

  func stop() {
    idle?.cancel()
    idle = nil
    try? input?.close()
    try? output?.close()
    input = nil
    output = nil
    process = nil
  }

  func make(_ bytes: Data) throws -> (String, Data) {
    idle?.cancel()
    if process?.isRunning != true {
      stop()
      try start()
    }
    guard let input, let output, let process else { throw Failure.invalid }
    let cleanup = DispatchWorkItem { [weak self] in self?.stop() }
    idle = cleanup
    defer { worker.asyncAfter(deadline: .now() + 10, execute: cleanup) }
    // Bound a hung system codec without blocking AppKit or restarting the host.
    let timeout = DispatchWorkItem { [weak process] in
      if let process, process.isRunning { process.terminate() }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
    defer { timeout.cancel() }
    let result: Data
    do {
      try input.send(bytes)
      result = try output.receive(limit: 524288)
    } catch {
      stop()
      throw error
    }
    guard !result.isEmpty else { throw Failure.invalid }
    let preview = try PropertyListDecoder().decode(Preview.self, from: result)
    return (preview.title, preview.bytes)
  }
}
