import AppKit
import SwiftUI

// Gelistirme yardimcisi: QLIP_DATA_DIR ile ayri bir klasorde ornek veri olusturur ve
// paneli her tema icin PNG'ye cizer. Kullanim: QLIP_DATA_DIR=/tmp/x Qlip --snapshot <klasor>
enum Snapshot {
    static func run(into dir: String, app: AppDelegate) {
        guard ProcessInfo.processInfo.environment["QLIP_DATA_DIR"] != nil else {
            print("--snapshot icin QLIP_DATA_DIR gerekli (gercek veriye dokunmamak icin)")
            exit(2)
        }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        seed(app)
        app.panel.snapshotMode = true

        let settings = app.settings
        let originalTheme = settings.themeID
        var jobs: [(String, () -> Void)] = []
        for theme in Theme.all {
            jobs.append(("\(theme.id)-history", {
                settings.themeID = theme.id
                app.panel.show(tab: .history)
            }))
            jobs.append(("\(theme.id)-vault", {
                app.panel.show(tab: .vault)
                app.panel.vm.vaultSelectedID = app.vault.entries.first?.id
            }))
        }
        jobs.append(("multi", {
            settings.themeID = "graphite"
            app.panel.show(tab: .history)
            let ids = app.store.items.filter { $0.kind == .text }.prefix(3).map(\.id)
            app.panel.vm.multi = Array(ids)
            app.panel.vm.selectedID = ids.last
        }))
        jobs.append(("image", {
            settings.themeID = "mocha"
            app.panel.show(tab: .history)
            app.panel.vm.selectedID = app.store.items.first { $0.kind == .image }?.id
        }))
        jobs.append(("editor", {
            settings.themeID = "nord"
            app.panel.show(tab: .vault)
            app.panel.vm.vaultDraft = app.vault.entries.first
        }))

        func step(_ i: Int) {
            guard i < jobs.count else {
                settings.themeID = originalTheme
                print("snapshot tamam: \(out.path)")
                exit(0)
            }
            jobs[i].1()
            app.panel.panel.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                capture(app.panel.panel, theme: settings.theme, to: out.appendingPathComponent("\(jobs[i].0).png"))
                app.panel.hide()
                step(i + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { step(0) }
    }

    private static func capture(_ window: NSWindow, theme: Theme, to url: URL) {
        guard let view = window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let pad: CGFloat = 36
        let size = NSSize(width: view.bounds.width + pad * 2, height: view.bounds.height + pad * 2)
        let img = NSImage(size: size, flipped: false) { rect in
            let dark = theme.appearance == .darkAqua
            let bg = NSGradient(colors: dark
                                ? [NSColor(srgbRed: 0.16, green: 0.20, blue: 0.36, alpha: 1), NSColor(srgbRed: 0.36, green: 0.18, blue: 0.34, alpha: 1)]
                                : [NSColor(srgbRed: 0.74, green: 0.82, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.95, green: 0.80, blue: 0.82, alpha: 1)])
            bg?.draw(in: rect, angle: -35)
            let frame = NSRect(x: pad, y: pad, width: view.bounds.width, height: view.bounds.height)
            let path = NSBezierPath(roundedRect: frame, xRadius: PanelController.cornerRadius, yRadius: PanelController.cornerRadius)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 24
            shadow.shadowOffset = NSSize(width: 0, height: -8)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.set()
            (dark ? NSColor(white: 0.12, alpha: 0.55) : NSColor(white: 0.97, alpha: 0.6)).setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
            path.addClip()
            rep.draw(in: frame)
            return true
        }
        if let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }

    private static func seed(_ app: AppDelegate) {
        guard app.store.items.isEmpty else { return }
        let s = app.store!
        func text(_ t: String, _ app: String, _ bundle: String, rich: Bool = false) {
            let html = rich ? Data("<b>\(t)</b>".utf8) : nil
            s.add(ClipDraft(kind: .text, text: t, html: html, sourceBundleID: bundle, sourceName: app,
                            hash: ClipDraft.hash(Data(t.utf8)), byteSize: t.utf8.count), maxItems: 500, maxImageBytes: 1 << 30)
        }
        // Gorsel: sahte ekran goruntusu
        let shot = NSImage(size: NSSize(width: 1200, height: 760), flipped: false) { r in
            NSGradient(colors: [NSColor.systemIndigo, NSColor.systemTeal])?.draw(in: r, angle: -30)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 64, weight: .bold), .foregroundColor: NSColor.white]
            ("Q3 Satış Raporu" as NSString).draw(at: NSPoint(x: 80, y: 560), withAttributes: attrs)
            let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 34), .foregroundColor: NSColor.white.withAlphaComponent(0.9)]
            ("Gelir: 4,2 milyon TL  ·  Büyüme %18" as NSString).draw(at: NSPoint(x: 80, y: 480), withAttributes: small)
            for i in 0..<8 {
                NSColor.white.withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: NSRect(x: 90 + i * 130, y: 80, width: 80, height: 60 + i * 38), xRadius: 8, yRadius: 8).fill()
            }
            return true
        }
        if let tiff = shot.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            s.add(ClipDraft(kind: .image, png: png, imageWidth: 1200, imageHeight: 760, sourceBundleID: "com.apple.screencaptureui",
                            sourceName: "Ekran Görüntüsü", hash: ClipDraft.hash(png), byteSize: png.count), maxItems: 500, maxImageBytes: 1 << 30)
            if let item = s.items.first(where: { $0.kind == .image }) {
                s.setOCR(item.id, text: "Q3 Satış Raporu\nGelir: 4,2 milyon TL · Büyüme %18")
            }
        }
        text("/Users/demo/Documents/Sunum.key\n/Users/demo/Documents/Bütçe.xlsx", "Finder", "com.apple.finder")
        text("#6366F1", "Figma", "com.figma.Desktop")
        text("func greet(name: String) -> String {\n    return \"Merhaba, \\(name)!\"\n}\n\nprint(greet(name: \"Qlip\"))", "Xcode", "com.apple.dt.Xcode")
        text("https://www.apple.com/tr/macos/", "Safari", "com.apple.Safari")
        text("Toplantı yarın 14:00'te, Zoom linkini takvime ekledim. Sunumdaki bütçe tablosunu son haliyle güncelleyip paylaşır mısın?", "Slack", "com.tinyspeck.slackmacgap", rich: true)
        text("ayse.yilmaz@example.com", "Mail", "com.apple.mail")
        text("TR12 0006 4000 0011 2345 6789 01", "Notlar", "com.apple.Notes")
        text("Kargo takip no: 7281 9930 1124", "Mesajlar", "com.apple.MobileSMS")
        if let pinned = s.items.first(where: { $0.text.contains("TR12") }) { s.togglePin(pinned.id) }
        if let pinned = s.items.first(where: { $0.text.contains("@example.com") }) { s.togglePin(pinned.id) }

        let now = Date()
        app.vault.loadDemo([
            VaultEntry(title: "Gmail", username: "demo@gmail.com", password: "kX9#vLm2!qRt7", url: "https://mail.google.com", notes: "", createdAt: now, updatedAt: now, favorite: true),
            VaultEntry(title: "Jira", username: "demo.kullanici", password: "Pr0je!Takip2026", url: "jira.example.com", notes: "SSO ile de girilebiliyor.", createdAt: now, updatedAt: now),
            VaultEntry(title: "Netflix", username: "aile@example.com", password: "dizi-gecesi-42", url: "netflix.com", notes: "", createdAt: now, updatedAt: now),
            VaultEntry(title: "Banka (internet şubesi)", username: "12345678", password: "Gz7$aQ!2", url: "", notes: "Şifre her 90 günde değişiyor.", createdAt: now, updatedAt: now),
            VaultEntry(title: "Wi-Fi Ofis", username: "", password: "kahve-ve-kod", url: "", notes: "Misafir ağı: Ofis-Guest", createdAt: now, updatedAt: now),
        ])
    }
}
