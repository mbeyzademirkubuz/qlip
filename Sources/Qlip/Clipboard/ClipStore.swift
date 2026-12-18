import AppKit
import Combine
import CryptoKit

// Panodan yakalanan ama henuz kaydedilmemis icerik.
struct ClipDraft {
    var kind: ClipKind
    var text: String = ""
    var rtf: Data?
    var html: Data?
    var png: Data?
    var imageWidth = 0
    var imageHeight = 0
    var sourceBundleID: String?
    var sourceName: String?
    var hash: String
    var byteSize: Int

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// Pano gecmisi: SQLite'ta kalici, bellekte en yeni basta sirali liste.
final class ClipStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    let images = ImageStore()
    private let db: SQLiteDB

    init() throws {
        db = try SQLiteDB(path: Paths.database.path)
        try migrate()
        items = try loadAll()
    }

    private func migrate() throws {
        if db.userVersion < 1 {
            try db.exec("""
            CREATE TABLE IF NOT EXISTS clips (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                text TEXT NOT NULL DEFAULT '',
                rtf BLOB,
                html BLOB,
                image_name TEXT,
                image_w INTEGER NOT NULL DEFAULT 0,
                image_h INTEGER NOT NULL DEFAULT 0,
                byte_size INTEGER NOT NULL DEFAULT 0,
                source_bundle TEXT,
                source_name TEXT,
                created_at REAL NOT NULL,
                pinned INTEGER NOT NULL DEFAULT 0,
                hash TEXT NOT NULL,
                ocr_text TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_clips_hash ON clips(hash);
            CREATE INDEX IF NOT EXISTS idx_clips_created ON clips(created_at);
            """)
            db.userVersion = 1
        }
    }

    private func loadAll() throws -> [ClipItem] {
        let s = try db.prepare("""
        SELECT id, kind, text, rtf, html, image_name, image_w, image_h, byte_size,
               source_bundle, source_name, created_at, pinned, hash, ocr_text
        FROM clips ORDER BY created_at DESC
        """)
        var result: [ClipItem] = []
        while s.next() {
            result.append(ClipItem(
                id: s.int(0), kind: ClipKind(rawValue: s.text(1) ?? "text") ?? .text,
                text: s.text(2) ?? "", rtf: s.blob(3), html: s.blob(4), imageName: s.text(5),
                imageWidth: Int(s.int(6)), imageHeight: Int(s.int(7)), byteSize: Int(s.int(8)),
                sourceBundleID: s.text(9), sourceName: s.text(10),
                createdAt: Date(timeIntervalSince1970: s.double(11)), pinned: s.int(12) != 0,
                hash: s.text(13) ?? "", ocrText: s.text(14)))
        }
        return result
    }

    /// Yeni icerigi ekler; ayni icerik zaten varsa en uste tasir. Eklenen/tasinan ogeyi doner.
    @discardableResult
    func add(_ draft: ClipDraft, maxItems: Int, maxImageBytes: Int) -> (item: ClipItem, isNew: Bool)? {
        if let existing = items.first(where: { $0.hash == draft.hash }) {
            bump(existing.id, source: (draft.sourceBundleID, draft.sourceName))
            return items.first.map { ($0, false) }
        }
        var imageName: String?
        if draft.kind == .image {
            guard let png = draft.png, let name = images.save(png: png) else { return nil }
            imageName = name
        }
        let now = Date()
        do {
            try db.run("""
            INSERT INTO clips (kind, text, rtf, html, image_name, image_w, image_h, byte_size,
                               source_bundle, source_name, created_at, pinned, hash)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
            """, [
                .text(draft.kind.rawValue), .text(draft.text),
                draft.rtf.map { .blob($0) } ?? .null, draft.html.map { .blob($0) } ?? .null,
                imageName.map { .text($0) } ?? .null,
                .int(Int64(draft.imageWidth)), .int(Int64(draft.imageHeight)), .int(Int64(draft.byteSize)),
                draft.sourceBundleID.map { .text($0) } ?? .null, draft.sourceName.map { .text($0) } ?? .null,
                .double(now.timeIntervalSince1970), .text(draft.hash),
            ])
        } catch {
            NSLog("Qlip: kayit eklenemedi: \(error)")
            if let imageName { images.delete(imageName) }
            return nil
        }
        let item = ClipItem(
            id: db.lastInsertID, kind: draft.kind, text: draft.text, rtf: draft.rtf, html: draft.html,
            imageName: imageName, imageWidth: draft.imageWidth, imageHeight: draft.imageHeight,
            byteSize: draft.byteSize, sourceBundleID: draft.sourceBundleID, sourceName: draft.sourceName,
            createdAt: now, pinned: false, hash: draft.hash, ocrText: nil)
        items.insert(item, at: 0)
        prune(maxItems: maxItems, maxImageBytes: maxImageBytes)
        return (item, true)
    }

    func bump(_ id: Int64, source: (String?, String?)? = nil) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: idx)
        item.createdAt = Date()
        if let source, source.0 != nil {
            item.sourceBundleID = source.0
            item.sourceName = source.1
        }
        items.insert(item, at: 0)
        try? db.run("UPDATE clips SET created_at = ?, source_bundle = ?, source_name = ? WHERE id = ?", [
            .double(item.createdAt.timeIntervalSince1970),
            item.sourceBundleID.map { .text($0) } ?? .null, item.sourceName.map { .text($0) } ?? .null,
            .int(id),
        ])
    }

    func togglePin(_ id: Int64) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].pinned.toggle()
        try? db.run("UPDATE clips SET pinned = ? WHERE id = ?", [.int(items[idx].pinned ? 1 : 0), .int(id)])
    }

    func setOCR(_ id: Int64, text: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].ocrText = text
        try? db.run("UPDATE clips SET ocr_text = ? WHERE id = ?", [.text(text), .int(id)])
    }

    func delete(_ ids: [Int64]) {
        let set = Set(ids)
        for item in items where set.contains(item.id) {
            if let name = item.imageName { images.delete(name) }
            try? db.run("DELETE FROM clips WHERE id = ?", [.int(item.id)])
        }
        items.removeAll { set.contains($0.id) }
    }

    func clear(keepPinned: Bool) {
        let ids = items.filter { !keepPinned || !$0.pinned }.map(\.id)
        delete(ids)
        try? db.exec("PRAGMA wal_checkpoint(TRUNCATE); VACUUM;")
    }

    /// Sabitlenmemis en eski ogeleri, adet ve toplam gorsel boyutu sinirina gore siler.
    func prune(maxItems: Int, maxImageBytes: Int) {
        var toDelete: [Int64] = []
        let unpinned = items.filter { !$0.pinned }
        if maxItems > 0, unpinned.count > maxItems {
            toDelete += unpinned.suffix(unpinned.count - maxItems).map(\.id)
        }
        if maxImageBytes > 0 {
            let deleting = Set(toDelete)
            var total = items.filter { $0.kind == .image && !deleting.contains($0.id) }.reduce(0) { $0 + $1.byteSize }
            for item in unpinned.reversed() where item.kind == .image && !deleting.contains(item.id) {
                if total <= maxImageBytes { break }
                total -= item.byteSize
                toDelete.append(item.id)
            }
        }
        if !toDelete.isEmpty { delete(toDelete) }
    }

    var totalImageBytes: Int { items.filter { $0.kind == .image }.reduce(0) { $0 + $1.byteSize } }
}
