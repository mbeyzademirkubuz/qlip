import AppKit
import SwiftUI

// AppKit tabanli arama alani: odak kontrolu SwiftUI'den daha guvenilir.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusToken: Int
    var fontSize: CGFloat
    var textColor: Color
    var placeholderColor: Color

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.usesSingleLineMode = true
        f.lineBreakMode = .byTruncatingTail
        f.delegate = context.coordinator
        f.cell?.isScrollable = true
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.parent = self
        if f.stringValue != text { f.stringValue = text }
        f.font = .systemFont(ofSize: fontSize + 2)
        f.textColor = NSColor(textColor)
        f.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: NSColor(placeholderColor),
            .font: NSFont.systemFont(ofSize: fontSize + 2),
        ])
        if context.coordinator.lastToken != focusToken {
            context.coordinator.lastToken = focusToken
            DispatchQueue.main.async {
                guard let window = f.window else { return }
                window.makeFirstResponder(f)
                f.currentEditor()?.selectedRange = NSRange(location: f.stringValue.utf16.count, length: 0)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        var lastToken = -1
        init(_ parent: SearchField) { self.parent = parent }
        func controlTextDidChange(_ obj: Notification) {
            guard let f = obj.object as? NSTextField else { return }
            parent.text = f.stringValue
        }
    }
}

struct KeyCap: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(theme.text.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(theme.border))
    }
}

struct KeyHint: View {
    @Environment(\.theme) private var theme
    let keys: String
    let label: String
    var body: some View {
        HStack(spacing: 5) {
            KeyCap(text: keys)
            Text(label).font(.system(size: 11)).foregroundStyle(theme.secondary)
        }
        .fixedSize()
    }
}

struct IconButton: View {
    @Environment(\.theme) private var theme
    let systemName: String
    var help: String = ""
    var tint: Color? = nil
    var size: CGFloat = 13
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint ?? theme.secondary)
                .frame(width: size + 15, height: size + 15)
                .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? theme.text.opacity(0.08) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct PillButton: View {
    @Environment(\.theme) private var theme
    let title: String
    var systemImage: String? = nil
    var shortcut: String? = nil
    var prominent = false
    var destructive = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 11.5, weight: .semibold)) }
                Text(title).font(.system(size: 12, weight: .medium))
                if let shortcut {
                    Text(shortcut).font(.system(size: 10.5, weight: .medium, design: .rounded)).opacity(0.65)
                }
            }
            .foregroundStyle(prominent ? theme.onAccent : (destructive ? Color.red : theme.text))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(prominent ? AnyShapeStyle(theme.accent) : AnyShapeStyle(theme.text.opacity(hovering ? 0.10 : 0.06)))
            )
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(prominent ? Color.clear : theme.border))
            .brightness(prominent && hovering ? 0.05 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let img = cache[bundleID] { return img }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = img
        return img
    }

    static func name(bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

struct SectionHeader: View {
    @Environment(\.theme) private var theme
    let title: String
    var body: some View {
        Text(title.uppercased(with: Locale(identifier: "tr_TR")))
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(theme.secondary.opacity(0.8))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 3)
    }
}

struct EmptyStateView: View {
    @Environment(\.theme) private var theme
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(theme.accent.opacity(0.85))
                .frame(width: 72, height: 72)
                .background(Circle().fill(theme.accent.opacity(0.10)))
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Hizli tek / cift tiklama ayrimi (SwiftUI count:2 tek tiklamayi geciktiriyor).
final class ClickTracker {
    static let shared = ClickTracker()
    private var lastKey: String?
    private var lastTime: TimeInterval = 0

    func isDoubleClick(_ key: String) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastKey = key; lastTime = now }
        return lastKey == key && now - lastTime < NSEvent.doubleClickInterval
    }
}

/// Panelin bos alanindan (ust/alt cubuk) tutup pencereyi surukletir. SwiftUI icerigi tiklamalari
/// kendisi yakaladigi icin "zeminden suruklenebilir" ayari tek basina yetmez; bu gorunum arka plana konur.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
