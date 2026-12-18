import AppKit
import Carbon.HIToolbox

// Gelistirme testi: kullanici senaryolarini gercek kodla, ayri veri klasorunde calistirir.
// Kullanim: open -n -W --env QLIP_DATA_DIR=<klasor> --env QLIP_PASTEBOARD=<pano adi>
//           [--env QLIP_PASTE_TARGET=<bundle id> --env QLIP_PASTE_OUT=<dosya>] Qlip.app --args --uitest
// Pano izleme testleri isimli panoya yazar; kullanicinin panosu test sonunda geri yuklenir.
// Kasa testleri ayri bir Anahtar Zinciri anahtari kullanir ve sonunda onu siler.
@MainActor
enum UITest {
    private static var passed = 0, failed = 0, skipped = 0
    private static var app: AppDelegate!
    private static var pc: PanelController { app.panel }
    private static var vm: PanelViewModel { app.panel.vm }
    private static var store: ClipStore { app.store }
    private static var vault: VaultStore { app.vault }
    private static var settings: AppSettings { app.settings }
    private static var savedGeneral: [[NSPasteboard.PasteboardType: Data]] = []
    private static let tpb: NSPasteboard = {
        let name = ProcessInfo.processInfo.environment["QLIP_PASTEBOARD"] ?? ""
        return NSPasteboard(name: NSPasteboard.Name(name.isEmpty ? "qlip-uitest" : name))
    }()

    static func run(app: AppDelegate) {
        guard Paths.isTestMode, ProcessInfo.processInfo.environment["QLIP_PASTEBOARD"] != nil else {
            print("--uitest icin QLIP_DATA_DIR ve QLIP_PASTEBOARD gerekli")
            exit(2)
        }
        self.app = app
        Task { @MainActor in
            savedGeneral = saveGeneral()
            let realKeyBefore = realVaultKeyDate()
            print("Qlip kullanici testi · Erisilebilirlik izni: \(Paster.isTrusted ? "var" : "yok")")
            settings.hasOnboarded = true
            settings.pasteDirectly = false
            settings.maxItems = 500
            settings.passwordClearSeconds = 30
            await wait(1.0)

            if ProcessInfo.processInfo.environment["QLIP_UITEST_ONLY"] == "paste" {
                for t in ["Yapistirma denemesi bir", "Yapistirma denemesi iki"] {
                    _ = store.add(ClipDraft(kind: .text, text: t, hash: ClipDraft.hash(Data(("t:" + t).utf8)), byteSize: t.utf8.count),
                                  maxItems: 500, maxImageBytes: 1 << 28)
                }
                _ = vault.unlockForTesting()
                await realPaste()
            } else {
                await capture()
                await panelKeys()
                await vaultFlows()
                await windowsAndPosition()
                await limits()
                await updater()
                await realPaste()
            }

            settings.pasteDirectly = true
            restoreGeneral(savedGeneral)
            VaultKeychain.delete()
            check(realVaultKeyDate() == realKeyBefore, "Guvenlik: gercek kasa anahtarina dokunulmadi")
            print("SONUC: \(passed) gecti, \(failed) kaldi, \(skipped) denenemedi")
            fflush(stdout)
            exit(failed == 0 ? 0 : 1)
        }
    }

    // MARK: - Senaryolar

    private static func capture() async {
        section("Pano izleme")
        let t1 = "Merhaba Qlip testi \(Int.random(in: 1000...9999))"
        copy(t1)
        check(await until(3) { store.items.first?.text == t1 }, "Kopyalanan metin gecmise duser")
        check(store.items.first?.sourceName != nil, "Kaynak uygulama adi kaydedilir")
        let n = store.items.count
        copy(t1)
        await wait(1.0)
        check(store.items.count == n, "Ayni metin ikinci kez eklenmez")
        copy("Ara metin")
        _ = await until(3) { store.items.first?.text == "Ara metin" }
        copy(t1)
        check(await until(3) { store.items.first?.text == t1 } && store.items.count == n + 1, "Tekrar kopyalanan eski metin en uste cikar")

        let bold = NSAttributedString(string: "Kalin yazi testi", attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        let rtf = try? bold.data(from: NSRange(location: 0, length: bold.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        tpb.clearContents()
        tpb.declareTypes([.string, .rtf], owner: nil)
        tpb.setString(bold.string, forType: .string)
        if let rtf { tpb.setData(rtf, forType: .rtf) }
        check(await until(3) { store.items.first?.text == bold.string && store.items.first?.rtf != nil }, "Bicimli metin (RTF) bicimiyle saklanir")

        copy("https://example.com/qlip")
        check(await until(3) { store.items.first?.detectedURL != nil }, "Baglanti taninir")

        let file = Paths.appSupport.appendingPathComponent("ornek-dosya.txt")
        try? "dosya".write(to: file, atomically: true, encoding: .utf8)
        tpb.clearContents()
        tpb.writeObjects([file as NSURL])
        check(await until(3) { store.items.first?.kind == .file && store.items.first?.text == file.path }, "Finder'dan kopyalanan dosya taninir")

        let code = "QLIPTEST \(Int.random(in: 1000...9999))"
        tpb.clearContents()
        tpb.declareTypes([.png], owner: nil)
        tpb.setData(textImage(code), forType: .png)
        check(await until(5) { store.items.first?.kind == .image }, "Ekran goruntusu (gorsel) kaydedilir")
        let ocrOK = await until(20) { store.items.first?.ocrText?.contains(code.split(separator: " ")[1]) == true }
        check(ocrOK, "Gorseldeki yazi okunur (OCR)", store.items.first?.ocrText ?? "ocr yok")
        vm.query = String(code.split(separator: " ")[1])
        check(vm.visibleItems.first?.kind == .image, "Aramada gorseldeki yazi bulunur")
        vm.query = ""

        let before = store.items.count
        tpb.clearContents()
        tpb.declareTypes([.string, .concealed], owner: nil)
        tpb.setString("gizli-sifre-123", forType: .string)
        tpb.setData(Data(), forType: .concealed)
        await wait(1.0)
        tpb.clearContents()
        tpb.declareTypes([.string, .transient], owner: nil)
        tpb.setString("gecici-123", forType: .string)
        tpb.setData(Data(), forType: .transient)
        await wait(1.0)
        check(store.items.count == before, "Sifre yoneticisinin gizli/gecici kopyalari kaydedilmez")

        copy("   \n  ")
        await wait(1.0)
        check(store.items.count == before, "Bos (yalniz bosluk) kopya kaydedilmez")

        settings.paused = true
        copy("duraklatilmisken kopya")
        await wait(1.0)
        check(!store.items.contains { $0.text == "duraklatilmisken kopya" }, "Duraklatilinca kaydetmez")
        settings.paused = false

        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            let old = settings.ignoredBundleIDs
            settings.ignoredBundleIDs = old + [front]
            copy("yok sayilan uygulamadan")
            await wait(1.0)
            check(!store.items.contains { $0.text == "yok sayilan uygulamadan" }, "Yok sayilan uygulamadan kopya kaydedilmez")
            settings.ignoredBundleIDs = old
        } else {
            skip("Yok sayilan uygulama", "on plandaki uygulama okunamadi")
        }

        copy(String(repeating: "a", count: 5 * 1024 * 1024))
        await wait(1.5)
        check(store.items.count == before, "Cok buyuk metin (4 MB ustu) kaydedilmez")
        copy("Merhaba dunya ikinci")
        _ = await until(3) { store.items.first?.text == "Merhaba dunya ikinci" }
    }

    private static func panelKeys() async {
        section("Panel ve klavye")
        pc.show(tab: .history)
        await wait(0.4)
        check(pc.panel.isVisible, "Kisayolla panel acilir")
        check(vm.tab == .history && vm.selectedID == vm.visibleItems.first?.id, "Acilista ilk oge secili")
        check(pc.panel.isKeyWindow, "Panel klavye odagini alir")

        press(kVK_DownArrow)
        check(vm.selectedID == vm.visibleItems[safe: 1]?.id, "Asagi ok ikinci ogeyi secer",
              "\(vm.visibleItems.count) oge, arama '\(vm.query)', filtre \(vm.filter), secili \(String(describing: vm.selectedID)), ilk iki \(vm.visibleItems.prefix(2).map(\.id))")
        press(kVK_UpArrow)
        check(vm.selectedID == vm.visibleItems.first?.id, "Yukari ok geri doner")
        press(kVK_DownArrow, [.shift]); press(kVK_DownArrow, [.shift])
        check(vm.multi.count == 3, "Shift+asagi ile coklu secim", "\(vm.multi.count)")
        press(kVK_Escape)
        check(vm.multi.isEmpty && pc.panel.isVisible, "Esc once coklu secimi birakir")

        vm.query = "merhaba"
        check(!vm.visibleItems.isEmpty && vm.visibleItems.allSatisfy { $0.searchableText.localizedStandardContains("merhaba") }, "Arama sonuclari suzer (buyuk/kucuk harf duyarsiz)")
        press(kVK_Escape)
        check(vm.query.isEmpty && pc.panel.isVisible, "Esc aramayi temizler")

        for f in [ClipFilter.link, .image, .file] {
            vm.filter = f
            check(!vm.visibleItems.isEmpty && vm.visibleItems.allSatisfy { f.matches($0) }, "Filtre: \(f.title)")
        }
        vm.filter = .all
        vm.ensureSelection()

        press(kVK_DownArrow)
        let toPin = vm.selectedID
        press(kVK_ANSI_P, [.command], "p")
        check(vm.visibleItems.first?.id == toPin && vm.visibleItems.first?.pinned == true, "Cmd+P sabitler, sabitlenen uste cikar")
        vm.filter = .pinned
        check(vm.visibleItems.count == 1, "Sabit filtresi yalnizca sabitlenenleri gosterir")
        vm.filter = .all
        vm.selectedID = toPin
        press(kVK_ANSI_P, [.command], "p")
        check(store.items.first { $0.id == toPin }?.pinned == false, "Cmd+P ikinci kez sabitlemeyi kaldirir")

        // Kopyala (dogrudan yapistirma kapali kipte)
        vm.ensureSelection()
        press(kVK_DownArrow)
        let item = vm.selectedItem
        press(kVK_ANSI_C, [.command], "c")
        check(NSPasteboard.general.string(forType: .string) == item?.text, "Cmd+C ogeyi panoya kopyalar")
        check(!pc.panel.isVisible, "Kopyaladiktan sonra panel kapanir")
        check(store.items.first?.id == item?.id, "Kullanilan oge en uste tasinir")
        await wait(0.3)
        check(store.items.first?.id == item?.id && store.items.filter { $0.text == item?.text }.count == 1, "Qlip'in kendi kopyasi gecmise tekrar dusmez")

        pc.show(tab: .history)
        await wait(0.3)
        if let rich = store.items.first(where: { $0.rtf != nil }) {
            vm.selectedID = rich.id
            press(kVK_Return)
            check(NSPasteboard.general.data(forType: .rtf) != nil, "Enter bicimli metni bicimiyle yapistirir")
            pc.show(tab: .history); await wait(0.2)
            vm.selectedID = rich.id
            press(kVK_Return, [.option])
            check(NSPasteboard.general.data(forType: .rtf) == nil && NSPasteboard.general.string(forType: .string) == rich.text, "Option+Enter duz metin yapistirir")
        } else { skip("Bicimli yapistirma", "RTF oge yok") }

        pc.show(tab: .history); await wait(0.2)
        let first = vm.visibleItems.first
        press(kVK_ANSI_1, [.command], "1")
        check(NSPasteboard.general.string(forType: .string) == first?.text || first?.kind != .text, "Cmd+1 ilk ogeyi yapistirir")

        pc.show(tab: .history); await wait(0.2)
        let texts = vm.visibleItems.filter { $0.kind == .text && $0.detectedURL == nil }.prefix(2)
        if texts.count == 2 {
            vm.selectedID = nil
            vm.multi = []
            texts.forEach { vm.toggleMulti($0.id) }
            press(kVK_Return)
            check(NSPasteboard.general.string(forType: .string) == texts.map(\.text).joined(separator: "\n"), "Coklu secim secim sirasiyla birlestirilip yapistirilir")
        } else { skip("Coklu yapistirma", "iki metin yok") }

        pc.show(tab: .history); await wait(0.2)
        if let img = store.items.first(where: { $0.kind == .image }) {
            vm.selectedID = img.id
            press(kVK_Return)
            check(NSPasteboard.general.data(forType: .png) != nil, "Gorsel oge gorsel olarak yapistirilir")
        }
        pc.show(tab: .history); await wait(0.2)
        if let f = store.items.first(where: { $0.kind == .file }) {
            vm.selectedID = f.id
            press(kVK_Return)
            let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            check(urls?.first?.path == f.text, "Dosya oge dosya olarak yapistirilir")
        }

        pc.show(tab: .history); await wait(0.2)
        press(kVK_DownArrow)
        let idx = vm.visibleItems.firstIndex { $0.id == vm.selectedID } ?? 0
        let del = vm.selectedID
        let next = vm.visibleItems[safe: idx + 1]?.id
        press(kVK_Delete, [.command])
        check(!store.items.contains { $0.id == del }, "Cmd+Delete secili ogeyi siler")
        check(vm.selectedID == next, "Silince secim bir sonraki ogeye gecer")

        press(kVK_ANSI_A, [.command], "a")
        check(vm.multi.count == vm.visibleItems.count, "Cmd+A hepsini secer")
        press(kVK_Escape)
        press(kVK_Escape)
        check(!pc.panel.isVisible, "Esc paneli kapatir")

        pc.show(tab: .history); await wait(0.2)
        pc.toggle(tab: .history)
        check(!pc.panel.isVisible, "Kisayola tekrar basmak paneli kapatir")
        pc.show(tab: .history); await wait(0.2)
        pc.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        check(!pc.panel.isVisible, "Baska uygulamaya gecince panel kapanir")
    }

    private static func vaultFlows() async {
        section("Kasa")
        check(vault.unlockForTesting() && !vault.isLocked, "Test kasasi acilir")
        pc.show(tab: .vault); await wait(0.3)
        check(vm.tab == .vault, "Kasa sekmesi acilir")

        press(kVK_ANSI_N, [.command], "n")
        check(vm.vaultDraft != nil && !vm.draftIsDirty, "Cmd+N bos kayit formu acar")
        pc.hide()
        pc.show(tab: .history); await wait(0.2)
        check(vm.vaultDraft == nil && vm.tab == .history, "Bos form yeniden acilista kapanir")

        pc.show(tab: .vault); await wait(0.2)
        press(kVK_ANSI_N, [.command], "n")
        vm.vaultDraft?.title = "Test Gmail"
        vm.vaultDraft?.username = "test@ornek.com"
        vm.vaultDraft?.password = "S3cret!x9"
        vm.vaultDraft?.url = "mail.google.com"
        check(vm.draftIsDirty, "Doldurulan form degismis sayilir")
        press(kVK_ANSI_S, [.command], "s")
        let gmail = vault.entries.first { $0.title == "Test Gmail" }
        check(gmail != nil && vm.vaultDraft == nil && vm.vaultSelectedID == gmail?.id, "Cmd+S kaydeder ve kaydi secer")
        check(FileManager.default.fileExists(atPath: Paths.vault.path), "Kasa dosyasi diske yazilir")
        if let data = try? Data(contentsOf: Paths.vault) {
            check(!String(decoding: data, as: UTF8.self).contains("S3cret") && !String(decoding: data, as: UTF8.self).contains("Gmail"), "Kasa dosyasi sifreli (duz metin icermez)")
        }

        press(kVK_ANSI_N, [.command], "n")
        vm.vaultDraft?.username = "basliksiz"
        press(kVK_ANSI_S, [.command], "s")
        check(vm.vaultDraft != nil && vm.toast == "Başlık boş olamaz" && vault.entries.count == 1, "Basliksiz kayit kaydedilmez, uyari cikar")
        press(kVK_Escape)
        check(vm.vaultDraft == nil && pc.panel.isVisible, "Esc formu kapatir, panel acik kalir")

        press(kVK_ANSI_N, [.command], "n")
        vm.vaultDraft?.title = "Banka"
        vm.vaultDraft?.username = "123456"
        vm.vaultDraft?.password = "banka-pass"
        press(kVK_ANSI_S, [.command], "s")
        let banka = vault.entries.first { $0.title == "Banka" }
        check(vault.entries.count == 2, "Ikinci kayit eklenir")

        // Tiklayinca ayrinti (1.0.7 duzeltmesi)
        vm.selectVaultEntry(gmail!.id)
        check(vm.vaultSelectedID == gmail?.id && vm.selectedEntry?.title == "Test Gmail", "Kayda tiklayinca ayrintilari acilir")
        press(kVK_ANSI_E, [.command], "e")
        vm.selectVaultEntry(banka!.id)
        check(vm.vaultDraft == nil && vm.vaultSelectedID == banka?.id, "Degismemis duzenleme formu tiklayinca kapanir")
        press(kVK_ANSI_E, [.command], "e")
        vm.vaultDraft?.notes = "degisti"
        vm.selectVaultEntry(gmail!.id)
        check(vm.vaultDraft != nil && vm.vaultSelectedID == banka?.id && vm.toast?.contains("Önce") == true, "Degismis form tiklamayla kaybolmaz, uyari cikar")
        press(kVK_Escape)

        vm.selectVaultEntry(gmail!.id)
        press(kVK_ANSI_E, [.command], "e")
        vm.vaultDraft?.password = "Yeni-Sifre-7"
        press(kVK_ANSI_S, [.command], "s")
        check(vault.entries.first { $0.id == gmail?.id }?.password == "Yeni-Sifre-7" && vault.entries.count == 2, "Duzenleme kaydedilir, kopya olusmaz")

        // Baska yerden bilgi toplarken (1.0.6)
        press(kVK_ANSI_N, [.command], "n")
        vm.vaultDraft?.title = "Yarim kayit"
        pc.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        check(pc.panel.isVisible, "Form acikken baska uygulamaya gecince panel acik kalir")
        pc.toggle(tab: .history)
        check(pc.panel.isVisible && vm.vaultDraft?.title == "Yarim kayit", "Kisayol arka plandaki paneli kapatmadan one getirir")
        pc.hide()
        pc.show(tab: .history); await wait(0.2)
        check(vm.tab == .vault && vm.vaultDraft?.title == "Yarim kayit", "Panel kapansa da yarim kayit korunur")
        press(kVK_Escape)

        // Kopyalama
        let historyCount = store.items.count
        settings.passwordClearSeconds = 2
        vm.vaultSelectedID = gmail?.id
        press(kVK_ANSI_C, [.command], "c")
        let gp = NSPasteboard.general
        check(gp.string(forType: .string) == "Yeni-Sifre-7" && gp.types?.contains(.concealed) == true, "Cmd+C sifreyi gizli olarak kopyalar")
        let changeAfterCopy = gp.changeCount
        await wait(2.6)
        if gp.changeCount == changeAfterCopy + 1 || gp.string(forType: .string) == nil {
            check(gp.string(forType: .string) == nil, "Kopyalanan sifre sure dolunca panodan silinir")
        } else {
            skip("Kopyalanan sifre sure dolunca panodan silinir", "pano bu sirada baska bir kopyayla degisti (dogru davranis: silinmez)")
        }
        check(store.items.count == historyCount, "Sifre pano gecmisine dusmez")
        settings.passwordClearSeconds = 30
        press(kVK_ANSI_B, [.command], "b")
        check(gp.string(forType: .string) == "test@ornek.com", "Cmd+B kullanici adini kopyalar")

        vm.query = "bank"
        check(vm.visibleEntries.map(\.title) == ["Banka"], "Kasada arama")
        vm.query = ""
        vault.toggleFavorite(banka!.id)
        check(vault.entries.first?.id == banka?.id, "Favori kayit uste cikar")
        press(kVK_DownArrow)
        check(vm.vaultSelectedID != nil, "Kasada ok tuslariyla gezinme")

        press(kVK_ANSI_L, [.command], "l")
        check(vault.isLocked && vault.entries.isEmpty, "Cmd+L kasayi kilitler, bilgiler bellekten silinir")
        check(vault.unlockForTesting() && vault.entries.count == 2 && vault.entries.contains { $0.password == "Yeni-Sifre-7" }, "Kilit acilinca kayitlar diskten geri gelir")

        let csv = "name,url,username,password,note\nGitHub,https://github.com,dev,gh-pass,\nSlack,https://slack.com,me,sl-pass,not\n"
        check(vault.importCSV(csv) == 2 && vault.importCSV(csv) == 0, "Tarayicidan CSV aktarma, tekrarinda kopya olusmaz")
        if let gh = vault.entries.first(where: { $0.title == "GitHub" }) {
            vault.delete(gh.id)
            _ = vault.lock(); _ = vault.unlockForTesting()
            check(!vault.entries.contains { $0.title == "GitHub" }, "Kayit silme kalici")
        }

        pc.show(tab: .history); await wait(0.2)
        press(kVK_Tab)
        check(vm.tab == .vault, "Tab ile kasaya gecilir")
        press(kVK_Tab)
        check(vm.tab == .history, "Tab ile gecmise donulur")
        pc.show(tab: .vault); await wait(0.2)
        vm.vaultSelectedID = gmail?.id
        press(kVK_Return)
        check(gp.string(forType: .string) == "Yeni-Sifre-7" && !pc.panel.isVisible, "Enter sifreyi yapistirir ve paneli kapatir")
        pc.hide()
    }

    private static func windowsAndPosition() async {
        section("Ayarlar ve panel konumu")
        pc.show(tab: .history); await wait(0.3)
        pc.openSettings()
        await wait(0.6)
        let sw = NSApp.windows.first { $0.title == "Qlip Ayarları" && $0.isVisible }
        check(sw != nil && !pc.panel.isVisible, "Disli ayarlari acar")
        sw?.performClose(nil)
        await wait(0.9)
        check(pc.panel.isVisible, "Ayarlar kapaninca panel geri gelir", "on plan: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-")")
        pc.hide()
        app.showSettings()
        await wait(0.4)
        NSApp.windows.first { $0.title == "Qlip Ayarları" && $0.isVisible }?.performClose(nil)
        await wait(0.5)
        check(!pc.panel.isVisible, "Menu cubugundan acilan ayarlar kapaninca panel acilmaz")

        pc.show(tab: .history); await wait(0.3)
        if let vf = pc.panel.screen?.visibleFrame {
            let target = NSPoint(x: vf.minX + 40, y: vf.minY + 60)
            pc.panel.setFrameOrigin(target)
            await wait(0.4)
            pc.hide()
            pc.show(tab: .history); await wait(0.3)
            let o = pc.panel.frame.origin
            check(abs(o.x - target.x) < 3 && abs(o.y - target.y) < 3, "Tasinan panel ayni yerde acilir", "\(o) != \(target)")
            let oldSize = settings.panelSize
            settings.panelSize = PanelSize.allCases.first { $0 != oldSize } ?? oldSize
            await wait(0.3)
            check(pc.panel.frame.size == settings.panelSize.size, "Panel boyutu ayari uygulanir")
            settings.panelSize = oldSize
            await wait(0.2)
            AppSettings.defaults.removeObject(forKey: "panelRelativePosition")
        }
        pc.hide()
    }

    private static func limits() async {
        section("Saklama sinirlari")
        settings.maxItems = 100
        let pinnedID = store.items.first { $0.kind == .text }?.id
        if let pinnedID, store.items.first(where: { $0.id == pinnedID })?.pinned == false { store.togglePin(pinnedID) }
        for i in 0..<110 {
            let t = "Toplu oge \(i)"
            _ = store.add(ClipDraft(kind: .text, text: t, hash: ClipDraft.hash(Data(("t:" + t).utf8)), byteSize: t.utf8.count),
                          maxItems: settings.maxItems, maxImageBytes: settings.maxImageMB * 1024 * 1024)
        }
        check(store.items.filter { !$0.pinned }.count == 100, "En fazla oge sinirina uyulur")
        check(store.items.contains { $0.id == pinnedID && $0.pinned }, "Sabitlenen oge sinirda silinmez")
        let reopened = try? ClipStore()
        check(reopened?.items.count == store.items.count, "Gecmis yeniden acilista ayni")
        settings.maxItems = 500
    }

    private static func updater() async {
        section("Guncelleme")
        let u = Updater.shared
        guard Bundle.main.infoDictionary?["QlipUpdateRemote"] != nil else {
            skip("Guncelleme denetimi", "bu derlemede guncelleme kaynagi yok (scripts/dist.env)")
            check(!u.isAvailable, "Kaynaksiz derlemede guncelleme kapali")
            return
        }
        check(u.mode == .direct || u.mode == .brew, "Guncelleme kipi bulunur", "\(u.mode)")
        u.check(installIfNewer: false)
        _ = await until(40) { if case .checking = u.status { return false }; return true }
        switch u.status {
        case .upToDate, .available: check(true, "Depodaki surum okunur (\(u.status))")
        default: check(false, "Depodaki surum okunur", "\(u.status)")
        }
    }

    private static func realPaste() async {
        section("Gercek yapistirma (baska uygulamaya)")
        let env = ProcessInfo.processInfo.environment
        guard let target = env["QLIP_PASTE_TARGET"], let out = env["QLIP_PASTE_OUT"] else {
            skip("Gercek yapistirma", "hedef uygulama verilmedi"); return
        }
        guard Paster.isTrusted else { skip("Gercek yapistirma", "bu derlemenin Erisilebilirlik izni yok"); return }
        settings.pasteDirectly = true
        func state() -> (text: String, attach: Int, bold: Int) {
            let s = (try? String(contentsOfFile: out, encoding: .utf8)) ?? ""
            var lines = s.components(separatedBy: "\n")
            let a = Int(lines.first?.replacingOccurrences(of: "ATTACH=", with: "") ?? "") ?? 0
            let b = Int(lines[safe: 1]?.replacingOccurrences(of: "BOLD=", with: "") ?? "") ?? 0
            lines.removeFirst(min(2, lines.count))
            return (lines.joined(separator: "\n"), a, b)
        }
        func targetFront() async -> Bool {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == target { return true }
            NSRunningApplication.runningApplications(withBundleIdentifier: target).first?.activate()
            return await until(2) { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == target }
        }
        func attempt(_ name: String, _ action: () -> Void, _ verify: ((text: String, attach: Int, bold: Int), (text: String, attach: Int, bold: Int)) -> Bool) async {
            guard await targetFront() else { skip(name, "hedef uygulama on planda degil (kullanici baska pencereye gecmis olabilir)"); return }
            pc.show(tab: .history)
            await wait(0.3)
            let before = state()
            let fb = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"
            action()
            await wait(0.05)
            let fm = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"
            await wait(1.6)
            let after = state()
            print("    [tani] once on plan: \(fb), yapistirirken: \(fm), sonra: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"), qlip aktif: \(NSApp.isActive), anahtar pencere: \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "yok"), pano: \(NSPasteboard.general.string(forType: .string)?.prefix(30) ?? "-")")
            check(verify(before, after), name, "once \(before.text.count) karakter, sonra \(after.text.count): \(after.text.suffix(60))")
        }
        // Onceki bolumler (saklama siniri) ornekleri silmis olabilir: bicimli metin ve gorsel ekle.
        let bold = NSAttributedString(string: "Kalin yapistirma", attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        let rtf = try? bold.data(from: NSRange(location: 0, length: bold.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        _ = store.add(ClipDraft(kind: .text, text: bold.string, rtf: rtf, hash: ClipDraft.hash(Data("r:kalin".utf8)), byteSize: 16),
                      maxItems: 500, maxImageBytes: 1 << 28)
        let png = textImage("GORSEL")
        _ = store.add(ClipDraft(kind: .image, png: png, imageWidth: 640, imageHeight: 200, hash: ClipDraft.hash(png), byteSize: png.count),
                      maxItems: 500, maxImageBytes: 1 << 28)
        guard let plain = store.items.first(where: { $0.kind == .text && $0.rtf == nil && $0.detectedURL == nil }) else { return }
        await attempt("Tek tik/Enter metni o anki uygulamaya yapistirir", { pc.paste(plain) }) { b, a in a.text.hasSuffix(plain.text) && a.text.count > b.text.count }
        if let rich = store.items.first(where: { $0.rtf != nil }) {
            // Duz yapistirma once: metin kutusu kalin yazinin arkasina yazilani da kalin yapar.
            await attempt("Option+Enter bicimsiz yapistirir", { pc.paste(rich, plain: true) }) { b, a in a.text.hasSuffix(rich.text) && a.bold == b.bold }
            await attempt("Bicimli metin bicimiyle yapisir", { pc.paste(rich) }) { b, a in a.text.hasSuffix(rich.text) && a.bold > b.bold }
        }
        let two = Array(store.items.filter { $0.kind == .text && $0.detectedURL == nil }.prefix(2))
        if two.count == 2 {
            await attempt("Coklu secim tek seferde yapisir", { pc.pasteMultiple(two) }) { _, a in a.text.hasSuffix(two.map(\.text).joined(separator: "\n")) }
        }
        if let img = store.items.first(where: { $0.kind == .image }) {
            await attempt("Gorsel yapisir", { pc.paste(img) }) { b, a in a.attach > b.attach }
        }
        if let e = vault.entries.first(where: { $0.title == "Test Gmail" }) {
            await attempt("Kasadan sifre yapisir", { pc.pastePassword(e) }) { _, a in a.text.hasSuffix(e.password) }
        }
        settings.pasteDirectly = false
    }

    // MARK: - Yardimcilar

    private static func section(_ name: String) { print("\n== \(name)") }

    private static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        if ok { passed += 1; print("  GECTI  \(name)") } else { failed += 1; print("  KALDI  \(name)  [\(detail())]") }
    }

    private static func skip(_ name: String, _ why: String) {
        skipped += 1; print("  DENENEMEDI  \(name)  [\(why)]")
    }

    private static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

    private static func until(_ timeout: Double, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if cond() { return true }
            await wait(0.1)
        }
        return cond()
    }

    private static func copy(_ s: String) {
        tpb.clearContents()
        tpb.declareTypes([.string], owner: nil)
        tpb.setString(s, forType: .string)
    }

    private static func press(_ code: Int, _ flags: NSEvent.ModifierFlags = [], _ chars: String = "") {
        let c: String
        switch code {
        case kVK_Return: c = "\r"
        case kVK_Escape: c = "\u{1b}"
        case kVK_Tab: c = "\t"
        default: c = chars
        }
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: pc.panel.windowNumber, context: nil, characters: c,
                                       charactersIgnoringModifiers: c, isARepeat: false, keyCode: UInt16(code)) else { return }
        _ = pc.handle(e)
    }

    private static func textImage(_ text: String) -> Data {
        let img = NSImage(size: NSSize(width: 640, height: 200), flipped: false) { r in
            NSColor.white.setFill(); r.fill()
            (text as NSString).draw(at: NSPoint(x: 30, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 54, weight: .bold), .foregroundColor: NSColor.black])
            return true
        }
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return Data() }
        return png
    }

    private static func saveGeneral() -> [[NSPasteboard.PasteboardType: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
    }

    private static func restoreGeneral(_ saved: [[NSPasteboard.PasteboardType: Data]]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let items = saved.map { dict -> NSPasteboardItem in
            let it = NSPasteboardItem()
            for (t, d) in dict { it.setData(d, forType: t) }
            return it
        }
        if !items.isEmpty { pb.writeObjects(items) }
    }

    /// Gercek kasa anahtarinin degistirilme tarihi (yalniz ozellik okunur, anahtarin kendisi okunmaz).
    private static func realVaultKeyDate() -> Date? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "com.qlip.app.vault",
                                kSecAttrAccount as String: "vault-key",
                                kSecReturnAttributes as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? [String: Any] else { return nil }
        return d[kSecAttrModificationDate as String] as? Date
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
