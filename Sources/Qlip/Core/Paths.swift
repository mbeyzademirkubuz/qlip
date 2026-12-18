import Foundation

// Uygulama verisinin tutuldugu klasorler.
// QLIP_DATA_DIR ortam degiskeni test/snapshot icin farkli bir klasor kullanmayi saglar.
enum Paths {
    /// Test/snapshot kipi: veri, ayarlar ve kasa anahtari kullanicinin gercek verisinden ayrilir.
    static let isTestMode: Bool = !(ProcessInfo.processInfo.environment["QLIP_DATA_DIR"] ?? "").isEmpty

    static let appSupport: URL = {
        let base: URL
        if let custom = ProcessInfo.processInfo.environment["QLIP_DATA_DIR"], !custom.isEmpty {
            base = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Qlip", isDirectory: true)
        }
        ensureDirectory(base)
        return base
    }()

    static let images: URL = {
        let u = appSupport.appendingPathComponent("images", isDirectory: true)
        ensureDirectory(u)
        return u
    }()

    static var database: URL { appSupport.appendingPathComponent("qlip.sqlite") }
    static var vault: URL { appSupport.appendingPathComponent("vault.bin") }
    static var vaultBackup: URL { appSupport.appendingPathComponent("vault.bin.bak") }

    private static func ensureDirectory(_ url: URL) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        }
    }
}
