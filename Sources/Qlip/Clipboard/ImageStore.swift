import AppKit
import ImageIO

// Gorseller diskte PNG dosyasi olarak, kucuk resimler bellekte (NSCache) tutulur.
final class ImageStore {
    private let thumbCache = NSCache<NSString, NSImage>()
    private let fullCache = NSCache<NSString, NSImage>()

    init() {
        thumbCache.countLimit = 400
        fullCache.countLimit = 6
    }

    func url(for name: String) -> URL { Paths.images.appendingPathComponent(name) }

    func save(png: Data) -> String? {
        let name = UUID().uuidString + ".png"
        do {
            try png.write(to: url(for: name), options: .atomic)
            return name
        } catch {
            NSLog("Qlip: gorsel kaydedilemedi: \(error)")
            return nil
        }
    }

    func delete(_ name: String) {
        thumbCache.removeObject(forKey: name as NSString)
        fullCache.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: url(for: name))
    }

    func data(for name: String) -> Data? { try? Data(contentsOf: url(for: name)) }

    func thumbnail(_ name: String, maxPixel: Int = 160) -> NSImage? {
        let key = "\(name)#\(maxPixel)" as NSString
        if let img = thumbCache.object(forKey: key) { return img }
        guard let src = CGImageSourceCreateWithURL(url(for: name) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        thumbCache.setObject(img, forKey: key)
        return img
    }

    func full(_ name: String) -> NSImage? {
        if let img = fullCache.object(forKey: name as NSString) { return img }
        guard let img = NSImage(contentsOf: url(for: name)) else { return nil }
        fullCache.setObject(img, forKey: name as NSString)
        return img
    }

    /// Pano verisinden PNG + piksel boyutu uretir (TIFF ise PNG'ye cevirir).
    static func normalize(data: Data, isPNG: Bool) -> (png: Data, width: Int, height: Int)? {
        if isPNG, let src = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            return (data, w, h)
        }
        guard let rep = NSBitmapImageRep(data: data),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return (png, rep.pixelsWide, rep.pixelsHigh)
    }
}
