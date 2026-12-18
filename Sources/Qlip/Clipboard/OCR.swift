import AppKit
import ImageIO
import Vision

// Gorsellerdeki metni (Vision) tanir; aramada ve "metni kopyala"da kullanilir.
enum OCR {
    private static let queue = DispatchQueue(label: "qlip.ocr", qos: .userInitiated)
    private static var debug: Bool { ProcessInfo.processInfo.environment["QLIP_DEBUG"] != nil }

    /// Vision "accurate" modeli her uygulama surumunde ilk kullanimda ~30-40 sn derlenir (Neural Engine).
    /// Ilk ekran goruntusu beklemesin diye acilista kucuk bir gorselle arka planda isitilir.
    static func warmUp() {
        let img = NSImage(size: NSSize(width: 240, height: 60), flipped: false) { r in
            NSColor.white.setFill()
            r.fill()
            ("Qlip 123" as NSString).draw(at: NSPoint(x: 10, y: 12), withAttributes: [.font: NSFont.systemFont(ofSize: 30)])
            return true
        }
        guard let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qlip-ocr-warmup.png")
        guard (try? png.write(to: url)) != nil else { return }
        recognize(url: url) { _ in try? FileManager.default.removeItem(at: url) }
    }

    static func recognize(url: URL, completion: @escaping (String?) -> Void) {
        // Menu cubugu uygulamasi arka planda App Nap'e girebilir; OCR suresince engelle.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                             reason: "Qlip OCR")
        queue.async {
            defer { ProcessInfo.processInfo.endActivity(activity) }
            let started = Date()
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            let wanted = ["tr-TR", "en-US"].filter { supported.contains($0) }
            if !wanted.isEmpty { request.recognitionLanguages = wanted }
            do {
                try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            } catch {
                NSLog("Qlip OCR hatasi: \(error)")
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if debug { NSLog("Qlip OCR bitti: \(lines.count) satir, \(String(format: "%.1f", Date().timeIntervalSince(started))) sn") }
            DispatchQueue.main.async { completion(text.isEmpty ? nil : text) }
        }
    }
}
