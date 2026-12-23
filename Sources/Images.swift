import AppKit
import CryptoKit
import ImageIO

let images = root.appendingPathComponent("Images")
func file(_ id: String,
          _ small: Bool = false) -> URL { images.appendingPathComponent(id + (small ? ".thumb" : ".original")) }
func digest(_ data: Data, _ kind: String) -> String { kind + Data(SHA256.hash(data: data)).base64EncodedString() }
func thumbnail(_ data: Data) throws -> (String, Data) {
    guard data.count <= 20 * 1_048_576,
          let source = CGImageSourceCreateWithData(
              data as CFData,
              [kCGImageSourceShouldCache: false] as CFDictionary
          ),
          CGImageSourceGetStatus(source) == .statusComplete,
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
          h > 0, w > 0, w <= 33_000_000 / h,
          let image = CGImageSourceCreateThumbnailAtIndex(
              source,
              0,
              [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 160,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary
          )
    else { throw Failure.invalid }
    let result = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(result, "public.png" as CFString, 1, nil)
    else { throw Failure.invalid }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw Failure.invalid }
    return ("图片   \(w) × \(h)", result as Data)
}

final class Previews {
    var cache = [String: CGImage](), order = [String](), cost = 0, generation = 0
    var pressure = false
    func purge() { generation += 1; cache.removeAll(); order = []; cost = 0 }
    func load(_ id: String, _ view: NSImageView) {
        view.identifier = .init(id)
        if let image = cache[id] {
            order.removeAll { $0 == id }; order.append(id)
            view.image = NSImage(cgImage: image, size: .zero); return
        }
        let g = generation
        worker.async { [weak view] in
            guard let source = CGImageSourceCreateWithURL(file(id, true) as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(
                      source,
                      0,
                      [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: 160,
                          kCGImageSourceShouldCacheImmediately: true,
                      ] as CFDictionary
                  ) else { return }
            DispatchQueue.main.async { [weak view] in
                guard self.generation == g, let view, view.identifier?.rawValue == id else { return }
                view.image = NSImage(cgImage: image, size: .zero)
                if self.pressure || self.cache[id] != nil { return }
                self.order.append(id); self.cache[id] = image; self.cost += image.height * image.bytesPerRow
                while self.cost > 5 * 1_048_576,
                      let old = self.cache
                          .removeValue(forKey: self.order.removeFirst())
                {
                    self.cost -= old.height * old.bytesPerRow
                }
            }
        }
    }
}

let previews = Previews()
