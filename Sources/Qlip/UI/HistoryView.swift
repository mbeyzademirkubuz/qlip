import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var store: ClipStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let items = vm.visibleItems
        Group {
            if items.isEmpty {
                if store.items.isEmpty {
                    EmptyStateView(icon: "doc.on.clipboard",
                                   title: "Henüz bir şey kopyalamadın",
                                   subtitle: "Kopyaladığın metinler, bağlantılar, dosyalar ve ekran görüntüleri burada birikir. İstediğin an \(settings.mainShortcut?.displayString ?? "kısayolla") aç.")
                } else {
                    EmptyStateView(icon: "magnifyingglass", title: "Sonuç yok",
                                   subtitle: "Aramanı ya da filtreyi değiştirmeyi dene.")
                }
            } else {
                HStack(spacing: 0) {
                    ClipList(items: items)
                        .frame(width: settings.showPreview ? settings.panelSize.size.width * 0.44 : nil)
                    if settings.showPreview {
                        Rectangle().fill(settings.theme.border).frame(width: 1)
                        PreviewPane()
                    }
                }
            }
        }
        .onAppear { vm.ensureSelection() }
        .onChange(of: store.items) { vm.ensureSelection() }
        .onChange(of: vm.query) { vm.selectedID = nil; vm.ensureSelection() }
    }
}

private struct ClipList: View {
    @EnvironmentObject var vm: PanelViewModel
    let items: [ClipItem]

    var body: some View {
        let hasPinnedSection = items.first?.pinned == true && items.contains { !$0.pinned }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if hasPinnedSection && index == 0 { SectionHeader(title: "Sabitlenenler") }
                        if hasPinnedSection && !item.pinned && items[index - 1].pinned {
                            SectionHeader(title: "Son kopyalananlar")
                        }
                        ClipRow(item: item, index: index,
                                selected: vm.selectedID == item.id,
                                multiOrder: vm.multi.firstIndex(of: item.id).map { $0 + 1 })
                            .id(item.id)
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.automatic)
            .onChange(of: vm.selectedID) {
                if let id = vm.selectedID { proxy.scrollTo(id) }
            }
        }
    }
}

struct ClipThumb: View {
    @EnvironmentObject var store: ClipStore
    @Environment(\.theme) private var theme
    let item: ClipItem
    var size: CGFloat = 32

    var body: some View {
        Group {
            if item.kind == .image, let name = item.imageName, let img = store.images.thumbnail(name) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else if let color = item.detectedColor {
                Color(nsColor: color)
            } else if item.kind == .file, let first = item.fileURLs.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().padding(2)
            } else if item.detectedURL != nil {
                symbol("link")
            } else if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().padding(2)
            } else {
                symbol("text.alignleft")
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(item.kind == .image || item.detectedColor != nil ? theme.border : .clear))
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: size, height: size)
            .background(theme.accent.opacity(0.12))
    }
}

private struct ClipRow: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme
    let item: ClipItem
    let index: Int
    let selected: Bool
    let multiOrder: Int?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            ClipThumb(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .font(.system(size: settings.textSize.base, weight: .medium))
                HStack(spacing: 4) {
                    Text(subtitle).lineLimit(1)
                }
                .font(.system(size: settings.textSize.base - 2))
                .foregroundStyle(theme.secondary)
            }
            Spacer(minLength: 4)
            if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(theme.accent).rotationEffect(.degrees(40))
            }
            if selected && vm.multi.isEmpty {
                DeleteButton { vm.controller?.delete([item.id]) }
            }
            if let multiOrder {
                Text("\(multiOrder)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.onAccent)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(theme.accent))
            } else if index < 9 {
                KeyCap(text: "⌘\(index + 1)").opacity(selected || hovering ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(selected ? theme.selection : (multiOrder != nil ? theme.accent.opacity(0.08) : (hovering ? theme.hover : .clear)))
        )
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? theme.accent.opacity(0.45) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift) {
                vm.toggleMulti(item.id)
            } else {
                // Tek tik: secip dogrudan onceki uygulamaya yapistirir.
                vm.multi = []
                vm.selectedID = item.id
                vm.controller?.paste(item)
            }
        }
        .onDrag { dragProvider() }
        .contextMenu { contextMenu }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let s = item.sourceName { parts.append(s) }
        parts.append(RelativeTime.string(item.createdAt))
        switch item.kind {
        case .text:
            if item.lineCount > 1 { parts.append("\(item.lineCount) satır") }
            else if item.detectedURL == nil { parts.append("\(item.text.count) karakter") }
            if item.isRich { parts.append("biçimli") }
        case .image:
            parts.append(item.sizeDescription)
            if item.ocrText != nil { parts.append("metin var") }
        case .file:
            parts.append(item.fileURLs.count == 1 ? "dosya" : "\(item.fileURLs.count) dosya")
        }
        return parts.joined(separator: " · ")
    }

    private func dragProvider() -> NSItemProvider {
        switch item.kind {
        case .image:
            if let name = item.imageName {
                return NSItemProvider(contentsOf: vm.store.images.url(for: name)) ?? NSItemProvider()
            }
            return NSItemProvider()
        case .file:
            return item.fileURLs.first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        case .text:
            return NSItemProvider(object: item.text as NSString)
        }
    }

    @ViewBuilder private var contextMenu: some View {
        Button("Yapıştır") { vm.controller?.paste(item) }
        if item.kind == .text && item.isRich {
            Button("Düz metin olarak yapıştır") { vm.controller?.paste(item, plain: true) }
        }
        Button("Kopyala") { vm.controller?.copyOnly(item) }
        if let ocr = item.ocrText {
            Button("Görseldeki metni kopyala") { vm.controller?.copyText(ocr) }
        }
        if item.kind == .image {
            Button("Görseli kaydet…") { vm.controller?.saveImage(item) }
        }
        if let url = item.detectedURL {
            Button("Tarayıcıda aç") { NSWorkspace.shared.open(url); vm.controller?.hide() }
        }
        if item.kind == .file {
            Button("Finder'da göster") { NSWorkspace.shared.activateFileViewerSelecting(item.fileURLs); vm.controller?.hide() }
        }
        Divider()
        Button(item.pinned ? "Sabitlemeyi kaldır" : "Sabitle") { vm.store.togglePin(item.id) }
        Button(vm.multi.contains(item.id) ? "Seçimden çıkar" : "Seçime ekle") { vm.toggleMulti(item.id) }
        Divider()
        Button("Sil", role: .destructive) { vm.controller?.delete([item.id]) }
    }
}

// MARK: - Onizleme

private struct PreviewPane: View {
    @EnvironmentObject var vm: PanelViewModel

    var body: some View {
        Group {
            if vm.multi.count > 1 {
                MultiPreview(items: vm.multiItems)
            } else if let item = vm.selectedItem {
                ItemPreview(item: item).id(item.id)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ItemPreview: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var store: ClipStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme
    let item: ClipItem

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            Rectangle().fill(theme.border).frame(height: 1)
            HStack(spacing: 8) {
                metaLine
                Spacer(minLength: 6)
                IconButton(systemName: item.pinned ? "pin.slash" : "pin", help: item.pinned ? "Sabitlemeyi kaldır (⌘P)" : "Sabitle (⌘P)") {
                    store.togglePin(item.id)
                }
                IconButton(systemName: "trash", help: "Sil (⌘⌫)") { vm.controller?.delete([item.id]) }
                PillButton(title: "Kopyala", shortcut: "⌘C") { vm.controller?.copyOnly(item) }
                PillButton(title: "Yapıştır", shortcut: "↩", prominent: true) { vm.controller?.paste(item) }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
        }
    }

    private var metaLine: some View {
        HStack(spacing: 6) {
            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
            Text([item.sourceName, RelativeTime.short.string(from: item.createdAt)].compactMap { $0 }.joined(separator: " · "))
                .lineLimit(1)
        }
        .font(.system(size: 11))
        .foregroundStyle(theme.secondary)
        .help(item.sizeDescription)
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            imageContent
        case .file:
            fileContent
        case .text:
            if let color = item.detectedColor {
                colorContent(color)
            } else if let url = item.detectedURL {
                linkContent(url)
            } else {
                textContent
            }
        }
    }

    private var imageContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let name = item.imageName, let img = store.images.full(name) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            }
            HStack(spacing: 10) {
                Label("\(item.imageWidth)×\(item.imageHeight)", systemImage: "aspectratio")
                Label(item.sizeDescription, systemImage: "internaldrive")
                Spacer()
                PillButton(title: "Kaydet…", systemImage: "square.and.arrow.down") { vm.controller?.saveImage(item) }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(theme.secondary)
            if let ocr = item.ocrText {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Görseldeki metin", systemImage: "text.viewfinder")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.secondary)
                        Spacer()
                        PillButton(title: "Metni kopyala", systemImage: "doc.on.doc") { vm.controller?.copyText(ocr) }
                    }
                    Text(ocr)
                        .font(.system(size: settings.textSize.base - 0.5))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(theme.surface))
                }
            }
        }
    }

    private var fileContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(item.fileURLs, id: \.self) { url in
                let exists = FileManager.default.fileExists(atPath: url.path)
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.lastPathComponent).font(.system(size: settings.textSize.base, weight: .medium)).lineLimit(1)
                        Text(exists ? url.deletingLastPathComponent().path : "Dosya artık yok")
                            .font(.system(size: 11)).foregroundStyle(exists ? theme.secondary : .red).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if exists {
                        IconButton(systemName: "magnifyingglass", help: "Finder'da göster") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                            vm.controller?.hide()
                        }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.surface))
            }
        }
    }

    private func colorContent(_ color: NSColor) -> some View {
        let c = color.usingColorSpace(.sRGB) ?? color
        return VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: color))
                .frame(height: 140)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.border))
            Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
            Text("rgb(\(Int(c.redComponent * 255)), \(Int(c.greenComponent * 255)), \(Int(c.blueComponent * 255)))")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.secondary)
                .textSelection(.enabled)
        }
    }

    private func linkContent(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "globe")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(theme.accent)
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.host ?? url.absoluteString).font(.system(size: 15, weight: .semibold))
                    Text(url.scheme?.uppercased() ?? "").font(.system(size: 11)).foregroundStyle(theme.secondary)
                }
            }
            Text(item.text)
                .font(.system(size: settings.textSize.base, design: .monospaced))
                .foregroundStyle(theme.secondary)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.surface))
            PillButton(title: "Tarayıcıda aç", systemImage: "arrow.up.right.square") {
                NSWorkspace.shared.open(url)
                vm.controller?.hide()
            }
        }
    }

    private var looksLikeCode: Bool {
        let t = item.text
        guard t.contains("\n") else { return false }
        let symbols = t.filter { "{}();=<>[]".contains($0) }.count
        return Double(symbols) / Double(max(t.count, 1)) > 0.03
    }

    private var textContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(item.text.prefix(30_000)))
                .font(looksLikeCode ? .system(size: settings.textSize.base - 0.5, design: .monospaced) : .system(size: settings.textSize.base + 0.5))
                .lineSpacing(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Label("\(item.text.count) karakter", systemImage: "character.cursor.ibeam")
                Label("\(item.text.split(whereSeparator: { $0.isWhitespace }).count) kelime", systemImage: "text.word.spacing")
                if item.isRich { Label("Biçimli metin", systemImage: "textformat") }
            }
            .font(.system(size: 11))
            .foregroundStyle(theme.secondary)
            .padding(.top, 4)
        }
    }
}

private struct MultiPreview: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme
    let items: [ClipItem]

    var body: some View {
        let allText = items.allSatisfy { $0.kind == .text }
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(items.count) öğe seçildi").font(.system(size: 16, weight: .semibold))
                        Text(allText
                             ? "Seçim sırasıyla \(settings.joinSeparator.title.lowercased(with: Locale(identifier: "tr_TR"))) ile birleştirilip tek seferde yapıştırılır."
                             : "Seçim sırasıyla art arda yapıştırılır.")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondary)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        HStack(spacing: 10) {
                            Text("\(i + 1)")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.onAccent)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(theme.accent))
                            ClipThumb(item: item, size: 26)
                            Text(item.title).lineLimit(2).font(.system(size: settings.textSize.base - 0.5))
                            Spacer()
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(theme.surface))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Rectangle().fill(theme.border).frame(height: 1)
            HStack(spacing: 8) {
                Spacer()
                PillButton(title: "Seçimi bırak", shortcut: "esc") { vm.multi = [] }
                PillButton(title: allText ? "Birleştir ve yapıştır" : "Sırayla yapıştır", shortcut: "↩", prominent: true) {
                    vm.controller?.pasteMultiple(items)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
        }
    }
}

/// Odaktaki satirda gorunen kucuk, sakin silme dugmesi; uzerine gelince belirginlesir.
private struct DeleteButton: View {
    @Environment(\.theme) private var theme
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(hovering ? Color.red.opacity(0.85) : theme.secondary.opacity(0.6))
                .frame(width: 20, height: 20)
                .background(Circle().fill(hovering ? Color.red.opacity(0.12) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Sil (⌘⌫)")
    }
}
