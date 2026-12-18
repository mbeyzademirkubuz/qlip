import AppKit

// Gelistirme oz-testi: QLIP_DATA_DIR=/tmp/x Qlip --selftest
// Anahtar Zinciri'ne ve gercek veriye dokunmaz.
enum SelfTest {
    private static var failures = 0

    private static func check(_ ok: Bool, _ name: String) {
        print(ok ? "  GECTI  \(name)" : "  KALDI  \(name)")
        if !ok { failures += 1 }
    }

    static func run() -> Int32 {
        guard ProcessInfo.processInfo.environment["QLIP_DATA_DIR"] != nil else {
            print("--selftest icin QLIP_DATA_DIR gerekli")
            return 2
        }
        print("Qlip oz-test")

        // CSV
        let csv = "name,url,username,password,note\r\nGmail,https://mail.google.com,a@b.com,\"p,ass\"\"w\",\"cok\nsatirli\"\nBos,https://x.com,u,,\n,https://site.org/login,kim,123,\n"
        let entries = CSVImport.entries(from: csv)
        check(entries.count == 2, "CSV: bos sifreli satir atlanir (2 kayit)")
        check(entries.first?.password == "p,ass\"w", "CSV: tirnak, virgul ve kacisli tirnak")
        check(entries.first?.notes == "cok\nsatirli", "CSV: cok satirli not")
        check(entries.last?.title == "site.org", "CSV: baslik yoksa alan adi")

        // Kasa yedegi
        let settings = AppSettings.shared
        let source = VaultStore(settings: settings)
        source.loadDemo(entries)
        do {
            let data = try source.exportData(password: "dogru-parola-123")
            check(!String(decoding: data, as: UTF8.self).contains("mail.google.com"), "Yedek: duz metin icermez")
            let target = VaultStore(settings: settings)
            target.loadDemo([])
            let n = try target.importData(data, password: "dogru-parola-123")
            check(n == 2 && target.entries.count == 2, "Yedek: dogru parolayla geri yukleme")
            let again = try target.importData(data, password: "dogru-parola-123")
            check(again == 0, "Yedek: ikinci yukleme kopya olusturmaz")
            var wrongRejected = false
            do { _ = try target.importData(data, password: "yanlis") } catch { wrongRejected = true }
            check(wrongRejected, "Yedek: yanlis parola reddedilir")
        } catch {
            check(false, "Yedek: \(error)")
        }

        // Sifreleme
        let key = VaultCrypto.randomBytes(32)
        let sk = CryptoKitKey.make(key)
        if let sealed = try? VaultCrypto.seal(Data("gizli".utf8), key: sk) {
            check((try? VaultCrypto.open(sealed, key: sk)) == Data("gizli".utf8), "AES-GCM: ac/kapa")
            var tampered = sealed
            tampered[tampered.count - 1] ^= 0xFF
            check((try? VaultCrypto.open(tampered, key: sk)) == nil, "AES-GCM: degistirilmis veri reddedilir")
        }

        // Sifre uretici
        let pw = PasswordGenerator.make()
        check(pw.count == 20 && pw.contains(where: \.isUppercase) && pw.contains(where: \.isLowercase) && pw.contains(where: \.isNumber),
              "Sifre uretici: 20 karakter, buyuk/kucuk/rakam")
        check(PasswordGenerator.strength(of: pw).rawValue >= PasswordGenerator.Strength.strong.rawValue, "Sifre uretici: guclu")
        check(PasswordGenerator.strength(of: "1234").rawValue == PasswordGenerator.Strength.weak.rawValue, "Guc olcer: 1234 zayif")

        // Gecmis deposu
        do {
            let store = try ClipStore()
            store.clear(keepPinned: false)
            func add(_ t: String) {
                store.add(ClipDraft(kind: .text, text: t, hash: ClipDraft.hash(Data(t.utf8)), byteSize: t.utf8.count),
                          maxItems: 3, maxImageBytes: 0)
            }
            add("bir"); add("iki"); add("uc")
            add("bir")
            check(store.items.count == 3 && store.items.first?.text == "bir", "Gecmis: ayni icerik tekrar eklenmez, en uste cikar")
            if let pin = store.items.last { store.togglePin(pin.id) }
            add("dort"); add("bes"); add("alti")
            check(store.items.filter { !$0.pinned }.count == 3, "Gecmis: sinir asilinca eskiler silinir")
            check(store.items.contains { $0.pinned }, "Gecmis: sabitlenen silinmez")
            let reopened = try ClipStore()
            check(reopened.items.count == store.items.count, "Gecmis: yeniden acilista kalici")
            store.clear(keepPinned: false)
        } catch {
            check(false, "Gecmis: \(error)")
        }

        // Tanima
        func item(_ t: String) -> ClipItem {
            ClipItem(id: 0, kind: .text, text: t, rtf: nil, html: nil, imageName: nil, imageWidth: 0, imageHeight: 0,
                     byteSize: 0, sourceBundleID: nil, sourceName: nil, createdAt: Date(), pinned: false, hash: "", ocrText: nil)
        }
        check(item("https://example.com/a?b=1").detectedURL != nil, "Tanima: baglanti")
        check(item("www.ornek.com").detectedURL != nil, "Tanima: www baglantisi")
        check(item("merhaba dunya").detectedURL == nil, "Tanima: duz metin baglanti degil")
        check(item("#6366F1").detectedColor != nil && item("fff").detectedColor != nil, "Tanima: renk kodu")
        check(Shortcut.defaultMain.displayString == "⇧⌘V", "Kisayol gosterimi: ⇧⌘V")

        // Guncelleme
        check(Updater.parseVersion(cask: "cask \"qlip\" do\n  version \"1.2.10\"\n  sha256 \"x\"") == "1.2.10", "Guncelleme: tariften surum okunur")
        check(Updater.isNewer("1.0.10", than: "1.0.9") && !Updater.isNewer("1.0.3", than: "1.0.3")
              && !Updater.isNewer("1.0.2", than: "1.0.10") && Updater.isNewer("1.1", than: "1.0.9"), "Guncelleme: surum karsilastirma")

        print(failures == 0 ? "SONUC: hepsi gecti" : "SONUC: \(failures) test kaldi")
        return failures == 0 ? 0 : 1
    }
}
