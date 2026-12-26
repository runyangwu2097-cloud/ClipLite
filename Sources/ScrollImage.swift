import AppKit
import ScreenCaptureKit

enum CaptureFailure: Error { case unavailable, invalid, tooLarge }

// Public geometry is in screen-local AppKit points with a bottom-left origin.
final class ScreenSource {
  let screen: NSScreen
  let id: CGDirectDisplayID
  var overlay: CGWindowID = 0 { didSet { filter = nil } }
  var windows = [CGRect]()
  private var filter: SCContentFilter?
  init(_ screen: NSScreen) {
    self.screen = screen
    id =
      (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
      ?? CGMainDisplayID()
  }
  var bounds: CGRect { CGRect(origin: .zero, size: screen.frame.size) }
  @MainActor func read(_ area: CGRect) async throws -> CGImage {
    let r = CGRect(
      x: area.minX, y: bounds.height - area.maxY, width: area.width, height: area.height)
    if #available(macOS 14.0, *) {
      if filter == nil {
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw CaptureFailure.unavailable
        }
        let own = content.applications.filter { $0.processID == getpid() }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let origin = CGDisplayBounds(id).origin
        windows = content.windows.compactMap { window in
          guard window.windowLayer == 0, window.owningApplication?.processID != getpid() else {
            return nil
          }
          let f = window.frame.offsetBy(dx: -origin.x, dy: -origin.y)
          let clipped = bounds.intersection(
            CGRect(x: f.minX, y: bounds.height - f.maxY, width: f.width, height: f.height))
          return clipped.width > 40 && clipped.height > 40 ? clipped : nil
        }
      }
      guard let filter else { throw CaptureFailure.unavailable }
      let options = SCStreamConfiguration()
      options.sourceRect = r
      options.width = Int((r.width * screen.backingScaleFactor).rounded())
      options.height = Int((r.height * screen.backingScaleFactor).rounded())
      options.showsCursor = false
      return try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: options)
    } else {
      let origin = CGDisplayBounds(id).origin
      guard
        let image = CGWindowListCreateImage(
          r.offsetBy(dx: origin.x, dy: origin.y),
          overlay == 0 ? .optionOnScreenOnly : .optionOnScreenBelowWindow, overlay,
          [.bestResolution])
      else { throw CaptureFailure.invalid }
      return image
    }
  }
}

// Serial use only. Retain the last viewport and a low-resolution signature per scanline.
// Append only new scanlines; never re-render the growing image for each frame.
final class ScrollImage {
  enum Result: Equatable {
    case same
    case added(Int)
    case unmatched, limit
  }
  private let width: Int, height: Int
  private var pixels = Data()
  private var signature = [Int]()
  private static let lanes = 48
  var rows: Int { pixels.count / (width * 4) }
  init(_ first: CGImage) throws {
    width = first.width
    height = first.height
    guard width >= 48, height >= 80, width <= 33_000_000 / height else {
      throw CaptureFailure.invalid
    }
    let (data, sign) = try normalize(first)
    pixels = data
    signature = sign
  }
  private func normalize(_ frame: CGImage) throws -> (Data, [Int]) {
    guard frame.width == width, frame.height == height else { throw CaptureFailure.invalid }
    var data = Data(count: width * height * 4)
    var signs = [Int](repeating: 0, count: Self.lanes * height)
    try data.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
      guard
        let ctx = CGContext(
          data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw CaptureFailure.invalid }
      ctx.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
      for y in 0..<height {
        for x in 0..<Self.lanes {
          let i = (y * width + (x + 1) * width / (Self.lanes + 1)) * 4
          signs[y * Self.lanes + x] = (Int(raw[i]) + 2 * Int(raw[i + 1]) + Int(raw[i + 2])) / 4
        }
      }
    }
    return (data, signs)
  }
  func append(_ image: CGImage) throws -> Result {
    let (bytes, next) = try normalize(image)
    if next == signature { return .same }
    let lanes = Self.lanes
    // Trim sticky headers and footers from both viewports, not from the output.
    let margin = min(180, height / 8)
    let edge = 2
    func error(_ shift: Int, _ samples: Int) -> Double {
      let overlap = height - shift
      let inset = min(margin, overlap / 4)
      let step = max(1, (overlap - 2 * inset) / samples)
      var delta = 0
      var n = 0
      for y in stride(from: inset, to: overlap - inset, by: step) {
        let old = (y + shift) * lanes
        let new = y * lanes
        for x in edge..<(lanes - edge) {
          delta += min(40, abs(signature[old + x] - next[new + x]))
        }
        n += lanes - 2 * edge
      }
      return Double(delta) / Double(max(n, 1))
    }
    var candidates = [(Int, Double)]()
    for shift in 0...(height - max(40, height / 5)) {
      let score = error(shift, 40)
      if score < 4 { candidates.append((shift, score)) }
    }
    let finalists = candidates.sorted { $0.1 < $1.1 }.prefix(12).map { ($0.0, error($0.0, height)) }
      .sorted { $0.1 < $1.1 }
    guard let best = finalists.first, best.1 < 2.2 else { return .unmatched }
    let shift = best.0
    if shift == 0 { return .same }
    if finalists.contains(where: { abs($0.0 - shift) > 2 && $0.1 <= best.1 + 0.015 }) {
      return .unmatched
    }
    guard rows + shift <= min(32760, 33_000_000 / width) else { return .limit }
    // Cut inside the verified overlap so a pinned bottom bar appears only once.
    let tail = (height - shift) / 2
    pixels.removeLast(tail * width * 4)
    pixels.append(bytes.suffix((shift + tail) * width * 4))
    signature = next
    return .added(shift)
  }
  // Bounded preview independent of the full stitched image's storage.
  func miniature() -> CGImage? {
    let h = rows
    let scale = min(168 / Double(width), 340 / Double(h))
    let w2 = max(1, Int(Double(width) * scale))
    let h2 = max(1, Int(Double(h) * scale))
    guard
      let ctx = CGContext(
        data: nil, width: w2, height: h2, bitsPerComponent: 8, bytesPerRow: w2 * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let ptr = ctx.data
    else { return nil }
    let out = ptr.assumingMemoryBound(to: UInt32.self)
    pixels.withUnsafeBytes { raw in
      let input = raw.bindMemory(to: UInt32.self)
      for y in 0..<h2 {
        for x in 0..<w2 { out[y * w2 + x] = input[(y * h / h2) * width + x * width / w2] }
      }
    }
    return ctx.makeImage()
  }

  func render() throws -> CGImage {
    guard let provider = CGDataProvider(data: pixels as CFData),
      let image = CGImage(
        width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw CaptureFailure.invalid }
    return image
  }
}
