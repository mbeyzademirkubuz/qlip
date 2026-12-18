import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

final class QlipPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension NSImage {
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let img = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }
}

// Kisayolla acilan yuzen panel ve klavye/yapistirma akisi.
final class PanelController: NSObject, NSWindowDelegate {
    let panel: QlipPanel
    let vm: PanelViewModel
    private let store: ClipStore
    private let vault: VaultStore
    private let settings: AppSettings
    private let effectView = NSVisualEffectView()
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var cancellables = Set<AnyCancellable>()
    private var askedForTrust = false
    /// Touch ID penceresi / kaydetme penceresi acikken odak kaybinda panel kapanmasin.
    var suppressAutoHide = false

    static let cornerRadius: CGFloat = 16

    init(store: ClipStore, vault: VaultStore, settings: AppSettings) {
        self.store = store
        self.vault = vault
        self.settings = settings
        vm = PanelViewModel(store: store, vault: vault)
        panel = QlipPanel(contentRect: NSRect(origin: .zero, size: settings.panelSize.size),
                          styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        vm.controller = self

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow
        panel.delegate = self

        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.maskImage = .roundedMask(radius: Self.cornerRadius)
        effectView.autoresizingMask = [.width, .height]

        let root = RootView()
            .environmentObject(vm)
            .environmentObject(store)
            .environmentObject(vault)
            .environmentObject(settings)
        let hosting = NSHostingView(rootView: root)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = Self.cornerRadius
        hosting.layer?.masksToBounds = true

        let container = NSView(frame: NSRect(origin: .zero, size: settings.panelSize.size))
        effectView.frame = container.bounds
        hosting.frame = container.bounds
        container.addSubview(effectView)
        container.addSubview(hosting)
        panel.contentView = container

        applyTheme()
        settings.$themeID.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.applyTheme() }.store(in: &cancellables)
        settings.$panelSize.dropFirst().receive(on: RunLoop.main).sink { [weak self] size in
            guard let self else { return }
            var f = self.panel.frame
            f.origin.y += f.height - size.size.height
            f.size = size.size
            self.panel.setFrame(f, display: true)
        }.store(in: &cancellables)
    }

    private func applyTheme() {
        let theme = settings.theme
        effectView.material = theme.material
        effectView.appearance = theme.nsAppearance
        panel.appearance = theme.nsAppearance
        panel.invalidateShadow()
    }

    var isVisible: Bool { panel.isVisible }

    func toggle(tab: PanelTab = .history) {
        // Kayit formu acikken panel baska uygulamaya gecince ekranda kalir; kisayol onu one getirir.
        if panel.isVisible && !panel.isKeyWindow && vm.vaultDraft != nil {
            refocus()
        } else if panel.isVisible && vm.tab == tab {
            hide()
        } else {
            show(tab: tab)
        }
    }

    /// Snapshot modunda panel klavye odagini almaz (kullanicinin yazdigi baska yere gitmesin).
    var snapshotMode = false

    func show(tab: PanelTab = .history) {
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        }
        vm.filter = .all
        vm.resetForOpen()
        // Yarim kalmis bir kasa kaydi varsa oradan devam et.
        vm.tab = vm.vaultDraft != nil ? .vault : tab
        if tab == .vault, vault.isLocked { unlockVault() }

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let size = settings.panelSize.size
            // Kullanici paneli tasidiysa ayni goreli konumda ac; yoksa ortanin biraz ustunde.
            let rel = savedRelativePosition ?? NSPoint(x: 0.5, y: 0.62)
            var origin = NSPoint(x: vf.minX + (vf.width - size.width) * rel.x,
                                 y: vf.minY + (vf.height - size.height) * rel.y)
            origin.x = min(max(origin.x, vf.minX), vf.maxX - size.width)
            origin.y = min(max(origin.y, vf.minY), vf.maxY - size.height)
            isPositioning = true
            panel.setFrame(NSRect(origin: origin, size: size), display: false)
            isPositioning = false
        }
        panel.alphaValue = 0
        if snapshotMode {
            panel.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            return
        }
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        panel.invalidateShadow()
        installKeyMonitor()
        DispatchQueue.main.async { self.vm.focusSearchToken += 1 }
    }

    func hide() {
        guard panel.isVisible else { return }
        removeKeyMonitor()
        panel.orderOut(nil)
        // Yarim kalan kasa kaydi (vaultDraft) bilerek korunur; panel yeniden acilinca form geri gelir.
        vm.revealPassword = false
    }

    /// Ekranda duran ama odagi kaybetmis paneli one getirir (sifirlamadan).
    private func refocus() {
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        }
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    // MARK: - Konum

    private static let positionKey = "panelRelativePosition"
    private var isPositioning = false

    /// Panelin ekrandaki goreli konumu (0...1); kullanici surukleyince kaydedilir.
    private var savedRelativePosition: NSPoint? {
        guard let a = AppSettings.defaults.array(forKey: Self.positionKey) as? [Double], a.count == 2 else { return nil }
        return NSPoint(x: a[0], y: a[1])
    }

    func windowDidMove(_ notification: Notification) {
        guard panel.isVisible, !isPositioning, !snapshotMode, let vf = panel.screen?.visibleFrame else { return }
        let f = panel.frame
        let w = max(vf.width - f.width, 1), h = max(vf.height - f.height, 1)
        let rx = min(max((f.minX - vf.minX) / w, 0), 1)
        let ry = min(max((f.minY - vf.minY) / h, 0), 1)
        AppSettings.defaults.set([Double(rx), Double(ry)], forKey: Self.positionKey)
    }

    func windowDidResignKey(_ notification: Notification) {
        // Kasa kaydi doldurulurken kullanici baska yerlerden bilgi toplayabilsin: panel acik kalir.
        if suppressAutoHide || vm.vaultDraft != nil { return }
        hide()
    }

    // MARK: - Eylemler (gecmis)

    func paste(_ item: ClipItem, plain: Bool = false) {
        Paster.write(item, images: store.images, plainOnly: plain)
        if settings.moveUsedToTop { store.bump(item.id) }
        deliver(copiedMessage: plain ? "Düz metin kopyalandı" : "Kopyalandı")
    }

    func copyOnly(_ item: ClipItem) {
        Paster.write(item, images: store.images)
        if settings.moveUsedToTop { store.bump(item.id) }
        hide()
        HUD.shared.show("Panoya kopyalandı")
    }

    func copyText(_ text: String, message: String = "Metin kopyalandı") {
        Paster.write(text: text)
        hide()
        HUD.shared.show(message)
    }

    /// Birden fazla ogeyi secim sirasiyla yapistirir: hepsi metinse birlestirir, degilse tek tek.
    func pasteMultiple(_ items: [ClipItem]) {
        guard !items.isEmpty else { return }
        if items.allSatisfy({ $0.kind == .text }) {
            let joined = items.map(\.text).joined(separator: settings.joinSeparator.value)
            Paster.write(text: joined)
            deliver(copiedMessage: "\(items.count) öğe birleştirildi")
            return
        }
        hide()
        guard settings.pasteDirectly, Paster.isTrusted else {
            let texts = items.filter { $0.kind != .image }.map(\.text)
            Paster.write(text: texts.joined(separator: settings.joinSeparator.value))
            HUD.shared.show("Sırayla yapıştırmak için Erişilebilirlik izni gerekli", icon: "exclamationmark.triangle.fill")
            requestTrustOnce()
            return
        }
        activatePrevious()
        var delay = 0.18
        for item in items {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                Paster.write(item, images: self.store.images)
                Paster.sendPasteKeystroke()
            }
            delay += 0.35
        }
    }

    private func deliver(copiedMessage: String) {
        hide()
        guard settings.pasteDirectly else {
            HUD.shared.show("Panoya kopyalandı")
            return
        }
        if Paster.isTrusted {
            activatePrevious()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Paster.sendPasteKeystroke() }
        } else {
            HUD.shared.show("\(copiedMessage) · doğrudan yapıştırma için izin gerekli")
            requestTrustOnce()
        }
    }

    /// Odagi yapistirilacak uygulamaya geri verir.
    private func activatePrevious() {
        if let app = previousApp, !app.isTerminated {
            app.activate()
        } else if NSApp.isActive {
            NSApp.hide(nil)
        }
    }

    private func requestTrustOnce() {
        guard !askedForTrust else { return }
        askedForTrust = true
        // Izin penceresi eski bir kayit yuzunden cikmayabilir; durumu ve "Izin ver" dugmesini
        // gosteren Ayarlar penceresini ac.
        AppDelegate.shared?.showSettings()
    }

    func delete(_ ids: [Int64]) {
        let items = vm.visibleItems
        let firstIdx = items.firstIndex { ids.contains($0.id) } ?? 0
        store.delete(ids)
        vm.multi.removeAll { ids.contains($0) }
        let remaining = vm.visibleItems
        vm.selectedID = remaining.isEmpty ? nil : remaining[min(firstIdx, remaining.count - 1)].id
    }

    func saveImage(_ item: ClipItem) {
        guard let name = item.imageName else { return }
        suppressAutoHide = true
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        savePanel.nameFieldStringValue = "Qlip \(stamp.string(from: item.createdAt)).png"
        NSApp.activate(ignoringOtherApps: true)
        savePanel.begin { [weak self] response in
            self?.suppressAutoHide = false
            if response == .OK, let url = savePanel.url, let data = self?.store.images.data(for: name) {
                try? data.write(to: url)
            }
            self?.hide()
        }
    }

    // MARK: - Eylemler (kasa)

    private var unlockGeneration = 0

    func unlockVault() {
        suppressAutoHide = true
        unlockGeneration += 1
        let generation = unlockGeneration
        vault.unlock { [weak self] ok in
            guard let self else { return }
            // Touch ID ve Anahtar Zinciri pencereleri kapanirken gelen gecikmeli "odak kaybi"
            // bildirimi paneli kapatmasin: korumayi biraz sonra kaldir.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.unlockGeneration == generation else { return }
                self.suppressAutoHide = false
            }
            if self.panel.isVisible {
                // Odak sistem penceresinden panele geri gelsin (onceki uygulama kaydi degismeden).
                self.panel.makeKeyAndOrderFront(nil)
                self.installKeyMonitor()
                self.vm.focusSearchToken += 1
            }
            if ok { self.vm.ensureVaultSelection() }
        }
    }

    func pastePassword(_ entry: VaultEntry) {
        vault.touch()
        Paster.writeSecret(entry.password, clearAfter: settings.passwordClearSeconds)
        hide()
        if settings.pasteDirectly, Paster.isTrusted {
            activatePrevious()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { Paster.sendPasteKeystroke() }
        } else {
            HUD.shared.show("Şifre kopyalandı · \(settings.passwordClearSeconds) sn sonra silinecek", icon: "key.fill")
            if settings.pasteDirectly { requestTrustOnce() }
        }
    }

    func copySecret(_ value: String, label: String) {
        vault.touch()
        Paster.writeSecret(value, clearAfter: settings.passwordClearSeconds)
        vm.showToast("\(label) kopyalandı · \(settings.passwordClearSeconds) sn")
    }

    func copyPlain(_ value: String, label: String) {
        vault.touch()
        Paster.write(text: value)
        vm.showToast("\(label) kopyalandı")
    }

    func openSettings() {
        hide()
        AppDelegate.shared?.showSettings(returnToPanel: true)
    }

    // MARK: - Klavye

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            return self.handle(event)
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private var textFieldHasSelection: Bool {
        guard let tv = panel.firstResponder as? NSTextView else { return false }
        return tv.selectedRange().length > 0
    }

    func handle(_ e: NSEvent) -> NSEvent? {
        guard let passed = handleKey(e) else { return nil }
        // Qlip'in "Duzen" menusu yok (menu cubugu uygulamasi); bu yuzden metin kutularinda
        // kes/kopyala/yapistir/tumunu sec/geri al kisayollari kendiliginden calismaz. Elle iletilir.
        if performTextEditCommand(passed) { return nil }
        return passed
    }

    private func performTextEditCommand(_ e: NSEvent) -> Bool {
        guard panel.firstResponder is NSText else { return false }
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else { return false }
        let action: Selector
        switch e.charactersIgnoringModifiers?.lowercased() ?? "" {
        case "x": action = #selector(NSText.cut(_:))
        case "c": action = #selector(NSText.copy(_:))
        case "v": action = #selector(NSText.paste(_:))
        case "a": action = #selector(NSText.selectAll(_:))
        case "z": action = flags.contains(.shift) ? Selector(("redo:")) : Selector(("undo:"))
        default: return false
        }
        return NSApp.sendAction(action, to: nil, from: panel)
    }

    private func handleKey(_ e: NSEvent) -> NSEvent? {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        let opt = flags.contains(.option)
        let shift = flags.contains(.shift)
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let code = Int(e.keyCode)

        // Kasa kaydi duzenlenirken tum tuslar form alanlarina gider (Esc haric).
        if vm.vaultDraft != nil {
            if code == kVK_Escape { vm.vaultDraft = nil; return nil }
            if cmd, chars == "s", let draft = vm.vaultDraft { saveDraft(draft); return nil }
            return e
        }

        switch code {
        case kVK_Escape:
            if !vm.multi.isEmpty { vm.multi = []; return nil }
            if !vm.query.isEmpty { vm.query = ""; return nil }
            hide()
            return nil
        case kVK_Tab:
            vm.tab = vm.tab == .history ? .vault : .history
            if vm.tab == .vault, vault.isLocked { unlockVault() } else { vm.ensureVaultSelection() }
            return nil
        case kVK_UpArrow, kVK_DownArrow:
            let delta = code == kVK_UpArrow ? -1 : 1
            if vm.tab == .history { vm.moveSelection(by: delta, extend: shift) } else { vm.moveVaultSelection(by: delta) }
            return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if vm.tab == .history {
                if !vm.multi.isEmpty { pasteMultiple(vm.multiItems) }
                else if let item = vm.selectedItem { paste(item, plain: opt) }
            } else {
                if vault.isLocked { unlockVault() }
                else if let entry = vm.selectedEntry { pastePassword(entry) }
            }
            return nil
        default:
            break
        }

        guard cmd else { return e }

        if chars == "," { openSettings(); return nil }
        if chars == "f" { vm.focusSearchToken += 1; return nil }
        if chars == "w" { hide(); return nil }

        if vm.tab == .history {
            if let n = Int(chars), (1...9).contains(n) {
                let items = vm.visibleItems
                if n <= items.count { paste(items[n - 1], plain: opt) }
                return nil
            }
            if code == kVK_Delete || code == kVK_ForwardDelete {
                let ids = vm.multi.isEmpty ? (vm.selectedID.map { [$0] } ?? []) : vm.multi
                if !ids.isEmpty { delete(ids) }
                return nil
            }
            switch chars {
            case "c":
                if textFieldHasSelection { return e }
                if let item = vm.selectedItem { copyOnly(item) }
                return nil
            case "p":
                if let id = vm.selectedID { store.togglePin(id) }
                return nil
            case "a":
                if vm.query.isEmpty || !(panel.firstResponder is NSTextView) {
                    vm.multi = vm.visibleItems.map(\.id)
                    return nil
                }
                return e
            default:
                return e
            }
        } else {
            guard !vault.isLocked else { return e }
            switch chars {
            case "n":
                vm.vaultDraft = .blank()
                return nil
            case "e":
                if let entry = vm.selectedEntry { vm.vaultDraft = entry }
                return nil
            case "c":
                if textFieldHasSelection { return e }
                if let entry = vm.selectedEntry { copySecret(entry.password, label: "Şifre") }
                return nil
            case "b", "u":
                if let entry = vm.selectedEntry { copyPlain(entry.username, label: "Kullanıcı adı") }
                return nil
            case "l":
                vault.lock()
                return nil
            default:
                return e
            }
        }
    }

    func saveDraft(_ draft: VaultEntry) {
        guard !draft.title.trimmingCharacters(in: .whitespaces).isEmpty else {
            vm.showToast("Başlık boş olamaz")
            return
        }
        vault.upsert(draft)
        vm.vaultSelectedID = draft.id
        vm.vaultDraft = nil
        vm.showToast("Kaydedildi")
    }
}
