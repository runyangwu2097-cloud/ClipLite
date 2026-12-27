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

// Serial use only. Index every stitched scanline so a return to earlier content never moves the frontier.
// Extend either edge, preserving the order of the captured scanlines.
final class ScrollImage {
  enum Result: Equatable {
    case same, revisited
    case added(Int)
    case unmatched, limit
  }
  private let width: Int, height: Int
  private var pixels = Data()
  private var signature = [UInt8]()
  private var lastView = [UInt8]()
  private static let lanes = 48
  private(set) var viewportTop = 0
  var viewport: Range<Int> { viewportTop..<(viewportTop + height) }
  var rowLimit: Int { min(32760, 33_000_000 / width) }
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
    lastView = sign
  }
  private func normalize(_ frame: CGImage) throws -> (Data, [UInt8]) {
    guard frame.width == width, frame.height == height else { throw CaptureFailure.invalid }
    var data = Data(count: width * height * 4)
    var signs = [UInt8](repeating: 0, count: Self.lanes * height)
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
          signs[y * Self.lanes + x] = UInt8((Int(raw[i]) + 2 * Int(raw[i + 1]) + Int(raw[i + 2])) / 4)
        }
      }
    }
    return (data, signs)
  }
  func append(_ image: CGImage) throws -> Result {
    let (bytes, next) = try normalize(image)
    if next == lastView { return .same }
    let lanes = Self.lanes
    let frontier = rows - height
    let margin = min(180, height / 8)
    // Compare the current viewport to absolute positions in the mosaic. Exclude
    // sticky bars and the outer lanes where scroll indicators tend to animate.
    func error(_ offset: Int, _ samples: Int, sparse: Bool = false) -> Double {
      // Negative offsets place the incoming viewport above the current top.
      let start = max(0, -offset)
      let overlap = min(height, rows - offset) - start
      let inset = min(margin, overlap / 4)
      let step = max(1, (overlap - 2 * inset) / samples)
      var delta = 0
      var n = 0
      for y in stride(from: start + inset, to: start + overlap - inset, by: step) {
        let old = (y + offset) * lanes
        let new = y * lanes
        for x in stride(from: 2, to: lanes - 2, by: sparse ? 4 : 1) {
          delta += min(40, abs(Int(signature[old + x]) - Int(next[new + x])))
          n += 1
        }
      }
      return Double(delta) / Double(max(n, 1))
    }

    // Locate the viewport in one coordinate system, including both overhangs.
    // Search nearby first so repeated content stays close to the previous view.
    let reach = height - max(40, height / 5)
    var candidates = [(top: Int, score: Double)]()
    let distance = max(viewportTop, frontier - viewportTop) + reach
    for d in 0...distance {
      for offset in [viewportTop - d, viewportTop + d] {
        guard offset >= -reach, offset <= frontier + reach,
          error(offset, 12, sparse: true) < 6 else { continue }
        let score = error(offset, 40)
        if score < 4 { candidates.append((offset, score)) }
        if d == 0 { break }
      }
    }
    // Bound full comparisons even on mostly blank pages. Stable ties prefer
    // the smallest movement, regardless of scroll direction.
    let matches = candidates.sorted { $0.score < $1.score }.prefix(16)
      .map { (top: $0.top, score: error($0.top, height)) }
    guard let best = matches.min(by: { $0.score < $1.score }), best.score < 2.2
    else { return .unmatched }
    let top = best.top
    if (0...frontier).contains(top) {
      let moved = top != viewportTop
      viewportTop = top
      lastView = next
      return moved ? .revisited : .same
    }
    let above = top < 0
    let shift = above ? -top : top - frontier
    guard rows + shift <= rowLimit else { return .limit }
    // Put the seam halfway through the overlap. Replace a sticky header
    // when extending up, or a sticky footer when extending down.
    let trim = (height - shift) / 2
    let cut = above ? 0..<trim : (rows - trim)..<rows
    let first = above ? 0 : height - shift - trim
    let incoming = first..<(first + shift + trim)
    func range(_ lines: Range<Int>, stride: Int) -> Range<Int> {
      (lines.lowerBound * stride)..<(lines.upperBound * stride)
    }
    pixels.replaceSubrange(range(cut, stride: width * 4), with: bytes[range(incoming, stride: width * 4)])
    signature.replaceSubrange(range(cut, stride: lanes), with: next[range(incoming, stride: lanes)])
    viewportTop = above ? 0 : rows - height
    lastView = next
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
