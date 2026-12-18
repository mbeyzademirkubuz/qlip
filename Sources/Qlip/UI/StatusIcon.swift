import AppKit

/// Menu cubugu simgesi: uygulama ikonundaki "Cam" cizimin tek renkli (template) hali.
/// Arkada egik, soluk bir kart; onde kiskacli kart, icinde gorsel kutusu ve satirlar.
/// Duraklatildiginda kartin icinde duraklat cubuklari gorunur.
enum StatusIcon {
    static func image(paused: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let front = CGRect(x: 3.0, y: 1.2, width: 9.6, height: 12.6)

            // Arka kart: saat yonunun tersine ~11 derece egik, soluk
            cg.saveGState()
            cg.translateBy(x: 11.3, y: 10.2)
            cg.rotate(by: 11 * .pi / 180)
            let back = CGRect(x: -4.8, y: -6.3, width: 9.6, height: 12.6)
            cg.setStrokeColor(NSColor.black.withAlphaComponent(0.5).cgColor)
            cg.setLineWidth(1.2)
            cg.addPath(CGPath(roundedRect: back, cornerWidth: 2.3, cornerHeight: 2.3, transform: nil))
            cg.strokePath()
            cg.restoreGState()

            // On kartin alanini temizle ki arka kartin cizgisi icinden gecmesin
            cg.saveGState()
            cg.setBlendMode(.clear)
            cg.addPath(CGPath(roundedRect: front.insetBy(dx: -0.9, dy: -0.9), cornerWidth: 3, cornerHeight: 3, transform: nil))
            cg.fillPath()
            cg.restoreGState()

            // On kart
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setFillColor(NSColor.black.cgColor)
            cg.setLineWidth(1.35)
            cg.addPath(CGPath(roundedRect: front, cornerWidth: 2.3, cornerHeight: 2.3, transform: nil))
            cg.strokePath()

            // Kiskac (ust kenarin ortasinda)
            let clip = CGRect(x: front.midX - 2.6, y: front.maxY - 1.3, width: 5.2, height: 2.8)
            cg.addPath(CGPath(roundedRect: clip, cornerWidth: 1.4, cornerHeight: 1.4, transform: nil))
            cg.fillPath()

            cg.setLineCap(.round)
            if paused {
                cg.setLineWidth(1.7)
                for x in [front.midX - 1.6, front.midX + 1.6] {
                    cg.move(to: CGPoint(x: x, y: 4.4))
                    cg.addLine(to: CGPoint(x: x, y: 9.6))
                }
                cg.strokePath()
            } else {
                // Gorsel kutusu
                let pic = CGRect(x: front.minX + 2.0, y: 7.4, width: front.width - 4.0, height: 3.4)
                cg.addPath(CGPath(roundedRect: pic, cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
                cg.fillPath()
                // Satirlar
                cg.setLineWidth(1.2)
                cg.move(to: CGPoint(x: front.minX + 2.3, y: 5.3)); cg.addLine(to: CGPoint(x: front.maxX - 2.3, y: 5.3))
                cg.move(to: CGPoint(x: front.minX + 2.3, y: 3.3)); cg.addLine(to: CGPoint(x: front.midX + 0.6, y: 3.3))
                cg.strokePath()
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = paused ? "Qlip (duraklatıldı)" : "Qlip"
        return img
    }
}
