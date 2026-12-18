import AppKit
import CryptoKit
import LocalAuthentication

struct VaultEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var username: String
    var password: String
    var url: String
    var notes: String
    var createdAt: Date
    var updatedAt: Date
    var favorite = false

    static func blank() -> VaultEntry {
        VaultEntry(title: "", username: "", password: "", url: "", notes: "", createdAt: Date(), updatedAt: Date())
    }

    var initial: String {
        String(title.trimmingCharacters(in: .whitespaces).first ?? "•").uppercased(with: Locale(identifier: "tr_TR"))
    }

    var openableURL: URL? {
        let t = url.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if let u = URL(string: t), u.scheme != nil { return u }
        return URL(string: "https://" + t)
    }
}

private struct VaultPayload: Codable {
    var version = 1
    var entries: [VaultEntry]
}

private struct VaultExport: Codable {
    var format = "qlip-vault"
    var version = 1
    var rounds: UInt32
    var salt: String
    var data: String
}

// Sifreli kasa: AES-GCM dosyasi, anahtar Anahtar Zinciri'nde, acilis Touch ID / Mac parolasi ile.
final class VaultStore: ObservableObject {
    @Published private(set) var isLocked = true
    @Published private(set) var entries: [VaultEntry] = []
    @Published private(set) var isUnlocking = false
    @Published var lastError: String?

    private var key: SymmetricKey?
    private var lockTimer: Timer?
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.lock()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lock()
        }
    }

    var fileExists: Bool { FileManager.default.fileExists(atPath: Paths.vault.path) }

    /// Touch ID ya da Mac parolasi ister; basariliysa kasayi cozer.
    func unlock(completion: ((Bool) -> Void)? = nil) {
        guard isLocked else { completion?(true); return }
        guard !isUnlocking else { completion?(false); return }
        let context = LAContext()
        context.localizedCancelTitle = "Vazgeç"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastError = VaultError.authUnavailable(error?.localizedDescription ?? "-").localizedDescription
            completion?(false)
            return
        }
        isUnlocking = true
        lastError = nil
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Qlip kasasını açmak için kimliğini doğrula") { ok, err in
            DispatchQueue.main.async {
                self.isUnlocking = false
                if ok {
                    completion?(self.openVault())
                } else {
                    if let e = err as? LAError, [.userCancel, .systemCancel, .appCancel].contains(e.code) {
                        self.lastError = nil
                    } else {
                        self.lastError = err?.localizedDescription
                    }
                    completion?(false)
                }
            }
        }
    }

    private func openVault() -> Bool {
        do {
            var keyData = try VaultKeychain.load()
            if keyData == nil {
                if fileExists { throw VaultError.keyMissing }
                let fresh = VaultCrypto.randomBytes(32)
                try VaultKeychain.save(fresh)
                keyData = fresh
            }
            let k = SymmetricKey(data: keyData!)
            if fileExists {
                let sealed = try Data(contentsOf: Paths.vault)
                let plain = try VaultCrypto.open(sealed, key: k)
                entries = try JSONDecoder.vault.decode(VaultPayload.self, from: plain).entries
            } else {
                entries = []
            }
            sortEntries()
            key = k
            isLocked = false
            lastError = nil
            touch()
            return true
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    /// Yalnizca test kipi: Touch ID istemeden, ayri test anahtariyla kasayi acar.
    func unlockForTesting() -> Bool {
        guard Paths.isTestMode, isLocked else { return !isLocked }
        return openVault()
    }

    /// Sadece --snapshot modu icin: Anahtar Zinciri kullanmadan ornek kayit gosterir.
    func loadDemo(_ list: [VaultEntry]) {
        entries = list
        sortEntries()
        isLocked = false
    }

    func lock() {
        lockTimer?.invalidate()
        lockTimer = nil
        key = nil
        entries = []
        isLocked = true
    }

    /// Her kullanimda otomatik kilit sayacini yeniden baslatir.
    func touch() {
        lockTimer?.invalidate()
        let minutes = settings.vaultAutoLockMinutes
        guard minutes > 0, !isLocked else { return }
        lockTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in
            self?.lock()
        }
    }

    func upsert(_ entry: VaultEntry) {
        var e = entry
        e.updatedAt = Date()
        if let idx = entries.firstIndex(where: { $0.id == e.id }) {
            entries[idx] = e
        } else {
            entries.append(e)
        }
        sortEntries()
        persist()
    }

    func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func toggleFavorite(_ id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].favorite.toggle()
        sortEntries()
        persist()
    }

    private func sortEntries() {
        entries.sort {
            if $0.favorite != $1.favorite { return $0.favorite }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    private func persist() {
        guard let key else { return }
        do {
            let plain = try JSONEncoder.vault.encode(VaultPayload(entries: entries))
            let sealed = try VaultCrypto.seal(plain, key: key)
            let fm = FileManager.default
            if fm.fileExists(atPath: Paths.vault.path) {
                try? fm.removeItem(at: Paths.vaultBackup)
                try? fm.copyItem(at: Paths.vault, to: Paths.vaultBackup)
            }
            try sealed.write(to: Paths.vault, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.vault.path)
            touch()
        } catch {
            lastError = "Kasa kaydedilemedi: \(error.localizedDescription)"
        }
    }

    // MARK: - Yedek

    func exportData(password: String) throws -> Data {
        let salt = VaultCrypto.randomBytes(16)
        let rounds: UInt32 = 310_000
        let k = VaultCrypto.deriveKey(password: password, salt: salt, rounds: rounds)
        let plain = try JSONEncoder.vault.encode(VaultPayload(entries: entries))
        let sealed = try VaultCrypto.seal(plain, key: k)
        let export = VaultExport(rounds: rounds, salt: salt.base64EncodedString(), data: sealed.base64EncodedString())
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(export)
    }

    /// Yedegi birlestirir (ayni kayit varsa yeni olan kazanir). Eklenen/guncellenen sayisini doner.
    func importData(_ data: Data, password: String) throws -> Int {
        guard let export = try? JSONDecoder().decode(VaultExport.self, from: data), export.format == "qlip-vault",
              let salt = Data(base64Encoded: export.salt), let sealed = Data(base64Encoded: export.data) else {
            throw VaultError.badFile
        }
        let k = VaultCrypto.deriveKey(password: password, salt: salt, rounds: export.rounds)
        guard let plain = try? VaultCrypto.open(sealed, key: k) else { throw VaultError.wrongPassword }
        let incoming = try JSONDecoder.vault.decode(VaultPayload.self, from: plain).entries
        return merge(incoming)
    }

    func importCSV(_ text: String) -> Int {
        merge(CSVImport.entries(from: text))
    }

    private func merge(_ incoming: [VaultEntry]) -> Int {
        var changed = 0
        for e in incoming {
            if let idx = entries.firstIndex(where: { $0.id == e.id }) {
                if e.updatedAt > entries[idx].updatedAt { entries[idx] = e; changed += 1 }
            } else if !entries.contains(where: { $0.title == e.title && $0.username == e.username && $0.password == e.password }) {
                entries.append(e)
                changed += 1
            }
        }
        if changed > 0 {
            sortEntries()
            persist()
        }
        return changed
    }

    /// Kasa dosyasini ve anahtarini tamamen siler.
    func reset() {
        lock()
        try? FileManager.default.removeItem(at: Paths.vault)
        try? FileManager.default.removeItem(at: Paths.vaultBackup)
        VaultKeychain.delete()
        lastError = nil
    }
}

extension JSONEncoder {
    static var vault: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var vault: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
