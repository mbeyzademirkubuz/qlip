import AppKit

enum ClipKind: String {
    case text, image, file
}

struct ClipItem: Identifiable, Equatable {
    var id: Int64
    var kind: ClipKind
    var text: String          // metin, dosya yollari (satir satir)
    var rtf: Data?
    var html: Data?
    var imageName: String?
    var imageWidth: Int
    var imageHeight: Int
    var byteSize: Int
    var sourceBundleID: String?
    var sourceName: String?
    var createdAt: Date
    var pinned: Bool
    var hash: String
    var ocrText: String?

    static func == (lhs: ClipItem, rhs: ClipItem) -> Bool {
        lhs.id == rhs.id && lhs.pinned == rhs.pinned && lhs.createdAt == rhs.createdAt && lhs.ocrText == rhs.ocrText
    }
}

extension ClipItem {
    var isRich: Bool { rtf != nil || html != nil }

    var fileURLs: [URL] {
        guard kind == .file else { return [] }
        return text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    var title: String {
        switch kind {
        case .text:
            let line = text.split(whereSeparator: \.isNewline)
                .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? text
            return String(line.prefix(240))
        case .image:
            return "Görsel  \(imageWidth)×\(imageHeight)"
        case .file:
            let names = fileURLs.map(\.lastPathComponent)
            if names.count <= 2 { return names.joined(separator: ", ") }
            return "\(names[0]) ve \(names.count - 1) dosya daha"
        }
    }

    var lineCount: Int { text.split(whereSeparator: \.isNewline).count }

    var detectedURL: URL? {
        guard kind == .text else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count < 2048, !t.contains(where: { $0.isWhitespace }) else { return nil }
        if let u = URL(string: t), let scheme = u.scheme?.lowercased(),
           ["http", "https", "ftp", "mailto"].contains(scheme), u.host != nil || scheme == "mailto" {
            return u
        }
        if t.lowercased().hasPrefix("www."), let u = URL(string: "https://" + t) { return u }
        return nil
    }

    var detectedColor: NSColor? {
        guard kind == .text else { return nil }
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6 || t.count == 3, t.allSatisfy(\.isHexDigit) else { return nil }
        if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
        guard let v = UInt32(t, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var searchableText: String {
        var parts = [text]
        if let ocrText { parts.append(ocrText) }
        if let sourceName { parts.append(sourceName) }
        return parts.joined(separator: " ")
    }

    var sizeDescription: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .file)
    }
}

enum RelativeTime {
    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.unitsStyle = .short
        return f
    }()

    static func string(_ date: Date) -> String {
        let delta = Date().timeIntervalSince(date)
        if delta < 45 { return "şimdi" }
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()

    static let full: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM yyyy, HH:mm"
        return f
    }()
}
