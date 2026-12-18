import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?
    static let showNotification = Notification.Name("com.qlip.app.show")

    let settings = AppSettings.shared
    private(set) var store: ClipStore!
    private(set) var vault: VaultStore!
    private(set) var panel: PanelController!
    private var monitor: PasteboardMonitor!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        // Tek kopya: zaten calisan bir Qlip varsa onun panelini acip cik.
        if let id = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current }
            if !others.isEmpty {
                DistributedNotificationCenter.default().postNotificationName(Self.showNotification, object: nil, userInfo: nil, deliverImmediately: true)
                NSApp.terminate(nil)
                return
            }
        }

        do {
            store = try ClipStore()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Qlip başlatılamadı"
            alert.informativeText = "Geçmiş veritabanı açılamadı: \(error)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        vault = VaultStore(settings: settings)
        panel = PanelController(store: store, vault: vault, settings: settings)
        if let snapshotDir = CommandLine.arguments.drop(while: { $0 != "--snapshot" }).dropFirst().first {
            // Snapshot modunda pano izlenmez; gercek pano icerigi ornek veriye karismaz.
            Snapshot.run(into: snapshotDir, app: self)
            return
        }

        monitor = PasteboardMonitor(store: store, settings: settings)
        monitor.start()
        if settings.ocrEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { OCR.warmUp() }
        }

        setupEditMenu()
        setupStatusItem()
        // Test/ekran goruntusu calismalarinda (ayri veri klasoru) guncelleme denetlenmez.
        if ProcessInfo.processInfo.environment["QLIP_DATA_DIR"] == nil {
            Updater.shared.start(settings: settings)
        }
        registerHotKeys()
        settings.$mainShortcut.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.registerHotKeys() }.store(in: &cancellables)
        settings.$vaultShortcut.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.registerHotKeys() }.store(in: &cancellables)
        settings.$paused.receive(on: RunLoop.main).sink { [weak self] paused in self?.updateStatusIcon(paused: paused) }.store(in: &cancellables)

        DistributedNotificationCenter.default().addObserver(forName: Self.showNotification, object: nil, queue: .main) { [weak self] _ in
            self?.panel.show()
        }

        let uiTest = CommandLine.arguments.contains("--uitest")
        if !settings.hasOnboarded && !uiTest { showOnboarding() }
        if uiTest { UITest.run(app: self) }

        // Gelistirme yoklamasi: panel odak alabiliyor mu, kisayol kayitli mi?
        if ProcessInfo.processInfo.environment["QLIP_PROBE"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.panel.show()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    let responder = self.panel.panel.firstResponder.map { String(describing: type(of: $0)) } ?? "yok"
                    print("PROBE key=\(self.panel.panel.isKeyWindow) visible=\(self.panel.panel.isVisible) responder=\(responder) kisayolHata=\(HotKeyStatus.shared.mainFailed) appActive=\(NSApp.isActive)")
                    self.panel.hide()
                    print("PROBE gizlendi visible=\(self.panel.panel.isVisible)")
                    fflush(stdout)
                    NSApp.terminate(nil)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show()
        return false
    }

    // MARK: - Kisayollar

    private func registerHotKeys() {
        // registerHotKeys ayarlar degistiginde yeni degerle cagrilir; @Published didSet sonrasi okunur.
        DispatchQueue.main.async { [self] in
            HotKeyStatus.shared.mainFailed = !HotKeyCenter.shared.register(id: 1, shortcut: settings.mainShortcut) { [weak self] in
                self?.panel.toggle(tab: .history)
            }
            HotKeyStatus.shared.vaultFailed = !HotKeyCenter.shared.register(id: 2, shortcut: settings.vaultShortcut) { [weak self] in
                self?.panel.toggle(tab: .vault)
            }
        }
    }

    var isPanelVisible: Bool { panel.isVisible }

    // MARK: - Duzen menusu

    /// Menu cubugu uygulamasinin gorunen bir menusu yok; ama metin kutularinda ⌘X/⌘C/⌘V/⌘A/⌘Z
    /// kisayollari "Duzen" menusu uzerinden calisir. Gorunmeyen bir ana menu bunlari saglar.
    private func setupEditMenu() {
        let main = NSMenu()
        // Ilk oge uygulama menusu yeridir; bos birakilir (⌘Q ile yanlislikla kapanmasin).
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Düzen")
        edit.addItem(NSMenuItem(title: "Geri al", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Yinele", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Tümünü seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    // MARK: - Menu cubugu

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon(paused: settings.paused)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusIcon(paused: Bool) {
        statusItem?.button?.image = StatusIcon.image(paused: paused)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: "Qlip'i aç", action: #selector(openPanel), keyEquivalent: "")
        if let s = settings.mainShortcut { open.title = "Qlip'i aç   \(s.displayString)" }
        menu.addItem(open)
        menu.addItem(NSMenuItem(title: "Kasayı aç", action: #selector(openVault), keyEquivalent: ""))
        menu.addItem(.separator())

        let recent = NSMenuItem(title: "Son kopyalananlar", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for item in store.items.prefix(10) {
            let title = item.title.count > 50 ? String(item.title.prefix(50)) + "…" : item.title
            let mi = NSMenuItem(title: title, action: #selector(copyRecent(_:)), keyEquivalent: "")
            mi.representedObject = item.id
            mi.target = self
            if item.kind == .image, let name = item.imageName, let thumb = store.images.thumbnail(name, maxPixel: 64) {
                thumb.size = NSSize(width: 18, height: 18)
                mi.image = thumb
            }
            sub.addItem(mi)
        }
        if sub.items.isEmpty { sub.addItem(NSMenuItem(title: "Henüz yok", action: nil, keyEquivalent: "")) }
        recent.submenu = sub
        menu.addItem(recent)
        menu.addItem(.separator())

        let pause = NSMenuItem(title: "Panoyu izlemeyi duraklat", action: #selector(togglePause), keyEquivalent: "")
        pause.state = settings.paused ? .on : .off
        menu.addItem(pause)
        menu.addItem(NSMenuItem(title: "Geçmişi temizle…", action: #selector(clearHistory), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Ayarlar…", action: #selector(openSettingsAction), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Qlip'ten çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    @objc private func openPanel() { DispatchQueue.main.async { self.panel.show(tab: .history) } }
    @objc private func openVault() { DispatchQueue.main.async { self.panel.show(tab: .vault) } }
    @objc private func togglePause() { settings.paused.toggle() }
    @objc private func openSettingsAction() { showSettings() }

    @objc private func copyRecent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int64, let item = store.items.first(where: { $0.id == id }) else { return }
        Paster.write(item, images: store.images)
        if settings.moveUsedToTop { store.bump(id) }
        HUD.shared.show("Panoya kopyalandı")
    }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Geçmiş temizlensin mi?"
        alert.informativeText = "Sabitlenen öğeler korunur. Bu işlem geri alınamaz."
        alert.addButton(withTitle: "Temizle")
        alert.addButton(withTitle: "Vazgeç")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { store.clear(keepPinned: true) }
    }

    // MARK: - Pencereler

    /// Ayarlar paneldeki dislisinden acildiysa pencere kapaninca panel geri gelir.
    private var returnToPanelAfterSettings = false

    func showSettings(returnToPanel: Bool = false) {
        returnToPanelAfterSettings = returnToPanel
        if settingsWindow == nil {
            let view = SettingsView()
                .environmentObject(settings)
                .environmentObject(store)
                .environmentObject(vault)
            let w = NSWindow(contentViewController: NSHostingController(rootView: view))
            w.title = "Qlip Ayarları"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                guard let self, self.returnToPanelAfterSettings else { return }
                self.returnToPanelAfterSettings = false
                // Pencere kapanip odak yerlesince ac; hemen acilirsa macOS odagi baska uygulamaya
                // verdiginde panel "odak kaybetti" diye kapanabiliyor.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.panel.show() }
            }
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func showOnboarding() {
        let view = OnboardingView { [weak self] in
            self?.onboardingWindow?.close()
            self?.onboardingWindow = nil
            self?.panel.show()
        }
        .environmentObject(settings)
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.title = "Qlip"
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.center()
        onboardingWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}
