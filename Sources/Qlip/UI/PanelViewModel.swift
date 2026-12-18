import AppKit
import Combine

enum PanelTab: String {
    case history, vault
}

enum ClipFilter: String, CaseIterable, Identifiable {
    case all, text, link, image, file, pinned
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "Tümü"
        case .text: return "Metin"
        case .link: return "Bağlantı"
        case .image: return "Görsel"
        case .file: return "Dosya"
        case .pinned: return "Sabit"
        }
    }
    var icon: String {
        switch self {
        case .all: return "square.stack"
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        case .pinned: return "pin"
        }
    }
    func matches(_ item: ClipItem) -> Bool {
        switch self {
        case .all: return true
        case .text: return item.kind == .text && item.detectedURL == nil
        case .link: return item.detectedURL != nil
        case .image: return item.kind == .image
        case .file: return item.kind == .file
        case .pinned: return item.pinned
        }
    }
}

// Panelin anlik durumu (sekme, arama, secim). Eylemler PanelController'da.
final class PanelViewModel: ObservableObject {
    @Published var tab: PanelTab = .history { didSet { if oldValue != tab { query = "" } } }
    @Published var query = ""
    @Published var filter: ClipFilter = .all
    @Published var selectedID: Int64?
    @Published var multi: [Int64] = []
    @Published var vaultSelectedID: UUID?
    @Published var vaultDraft: VaultEntry?
    @Published var revealPassword = false
    @Published var focusSearchToken = 0
    @Published var toast: String?

    let store: ClipStore
    let vault: VaultStore
    weak var controller: PanelController?
    private var toastWork: DispatchWorkItem?

    init(store: ClipStore, vault: VaultStore) {
        self.store = store
        self.vault = vault
    }

    // MARK: Gecmis

    var visibleItems: [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let filtered = store.items.filter { item in
            filter.matches(item) && (q.isEmpty || item.searchableText.localizedStandardContains(q))
        }
        // Sabitlenenler ustte (tum gorunumde)
        if filter == .all || filter == .pinned {
            return filtered.filter(\.pinned) + filtered.filter { !$0.pinned }
        }
        return filtered
    }

    var selectedItem: ClipItem? {
        guard let id = selectedID else { return nil }
        return store.items.first { $0.id == id }
    }

    var multiItems: [ClipItem] {
        multi.compactMap { id in store.items.first { $0.id == id } }
    }

    func ensureSelection() {
        let items = visibleItems
        if let id = selectedID, items.contains(where: { $0.id == id }) { return }
        selectedID = items.first?.id
        multi.removeAll { id in !store.items.contains { $0.id == id } }
    }

    func moveSelection(by delta: Int, extend: Bool) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID } ?? -1
        let next = max(0, min(items.count - 1, current + delta))
        if extend {
            if let cur = selectedID, !multi.contains(cur) { multi.append(cur) }
            let id = items[next].id
            if !multi.contains(id) { multi.append(id) }
        }
        selectedID = items[next].id
    }

    func toggleMulti(_ id: Int64) {
        if multi.isEmpty, let cur = selectedID, cur != id { multi.append(cur) }
        if let idx = multi.firstIndex(of: id) {
            multi.remove(at: idx)
        } else {
            multi.append(id)
        }
        selectedID = id
    }

    // MARK: Kasa

    var visibleEntries: [VaultEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return vault.entries }
        return vault.entries.filter {
            $0.title.localizedStandardContains(q) || $0.username.localizedStandardContains(q)
                || $0.url.localizedStandardContains(q) || $0.notes.localizedStandardContains(q)
        }
    }

    /// Acik kayit formunda kaydedilmemis bir degisiklik var mi?
    var draftIsDirty: Bool {
        guard let d = vaultDraft else { return false }
        if let original = vault.entries.first(where: { $0.id == d.id }) {
            return d.title != original.title || d.username != original.username || d.password != original.password
                || d.url != original.url || d.notes != original.notes
        }
        return !(d.title.isEmpty && d.username.isEmpty && d.password.isEmpty && d.url.isEmpty && d.notes.isEmpty)
    }

    /// Kasa listesinde bir kayda tiklandi: form bos/degismemisse kapatip kaydi gosterir.
    func selectVaultEntry(_ id: UUID) {
        if vaultDraft != nil {
            guard !draftIsDirty else {
                showToast("Önce kaydı kaydet (⌘S) ya da vazgeç (esc)")
                return
            }
            vaultDraft = nil
        }
        vaultSelectedID = id
        revealPassword = false
    }

    var selectedEntry: VaultEntry? {
        guard let id = vaultSelectedID else { return nil }
        return vault.entries.first { $0.id == id }
    }

    func ensureVaultSelection() {
        let list = visibleEntries
        if let id = vaultSelectedID, list.contains(where: { $0.id == id }) { return }
        vaultSelectedID = list.first?.id
    }

    func moveVaultSelection(by delta: Int) {
        let list = visibleEntries
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == vaultSelectedID } ?? -1
        let next = max(0, min(list.count - 1, current + delta))
        vaultSelectedID = list[next].id
        revealPassword = false
    }

    // MARK: Bildirim

    func showToast(_ message: String) {
        toastWork?.cancel()
        toast = message
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func resetForOpen() {
        query = ""
        multi = []
        revealPassword = false
        // Bos ya da degismemis bir form yeniden acilista tasinmaz; yalnizca yarim kalan kayit korunur.
        if !draftIsDirty { vaultDraft = nil }
        selectedID = nil
        ensureSelection()
        focusSearchToken += 1
    }
}
