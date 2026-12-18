import AppKit
import SwiftUI

struct VaultView: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var vault: VaultStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Group {
            if vault.isLocked {
                VaultLockedView()
            } else {
                HStack(spacing: 0) {
                    VaultList()
                        .frame(width: settings.panelSize.size.width * 0.38)
                    Rectangle().fill(settings.theme.border).frame(width: 1)
                    Group {
                        if vm.vaultDraft != nil {
                            VaultEditor()
                        } else if let entry = vm.selectedEntry {
                            VaultDetail(entry: entry).id(entry.id)
                        } else {
                            EmptyStateView(icon: "key.horizontal", title: "Henüz kayıt yok",
                                           subtitle: "Hesap şifrelerini burada güvenle sakla. Yeni kayıt için ⌘N, tarayıcıdan aktarmak için Ayarlar → Kasa.")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { vm.ensureVaultSelection() }
        .onChange(of: vault.entries) { vm.ensureVaultSelection() }
        .onChange(of: vm.query) { vm.vaultSelectedID = nil; vm.ensureVaultSelection() }
        .onChange(of: vm.vaultSelectedID) { vault.touch() }
    }
}

private struct VaultLockedView: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var vault: VaultStore
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(LinearGradient(colors: [theme.accent.opacity(0.28), theme.accent.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 92, height: 92)
                Image(systemName: "lock.fill").font(.system(size: 36, weight: .medium)).foregroundStyle(theme.accent)
            }
            Text("Kasa kilitli").font(.system(size: 17, weight: .semibold))
            Text(vault.fileExists
                 ? "Şifrelerin bu Mac'te şifrelenmiş olarak saklanıyor.\nAçmak için Touch ID ya da Mac parolanı kullan."
                 : "Hesap şifrelerini tek yerde, şifreli olarak sakla.\nKasa ilk açılışta oluşturulur; Touch ID ya da Mac parolanla korunur.")
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondary)
                .multilineTextAlignment(.center)
            if vault.isUnlocking {
                ProgressView().controlSize(.small).padding(.top, 4)
            } else {
                PillButton(title: vault.fileExists ? "Kilidi aç" : "Kasayı oluştur", systemImage: "touchid", shortcut: "↩", prominent: true) {
                    vm.controller?.unlockVault()
                }
                .padding(.top, 4)
            }
            if let err = vault.lastError {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Avatar: View {
    let entry: VaultEntry
    var size: CGFloat = 30
    private static let palette: [UInt32] = [0x6366F1, 0x0EA5E9, 0x10B981, 0xF59E0B, 0xEF4444, 0xEC4899, 0x8B5CF6, 0x14B8A6]

    var body: some View {
        let idx = abs(entry.title.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }) % Self.palette.count
        let base = Color(hex: Self.palette[idx])
        Text(entry.initial)
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28).fill(
                LinearGradient(colors: [base, base.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)))
    }
}

private struct VaultList: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var vault: VaultStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme

    var body: some View {
        let entries = vm.visibleEntries
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(entries) { entry in
                            row(entry).id(entry.id)
                        }
                        if entries.isEmpty && !vault.entries.isEmpty {
                            Text("Sonuç yok").font(.system(size: 12)).foregroundStyle(theme.secondary).padding(.top, 30)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: vm.vaultSelectedID) {
                    if let id = vm.vaultSelectedID { proxy.scrollTo(id) }
                }
            }
            Rectangle().fill(theme.border).frame(height: 1)
            HStack {
                PillButton(title: "Yeni kayıt", systemImage: "plus", shortcut: "⌘N") { vm.vaultDraft = .blank() }
                Spacer()
                IconButton(systemName: "lock", help: "Kasayı kilitle (⌘L)") { vault.lock() }
            }
            .padding(.horizontal, 10)
            .frame(height: 46)
        }
    }

    private func row(_ entry: VaultEntry) -> some View {
        let selected = vm.vaultSelectedID == entry.id
        return HStack(spacing: 10) {
            Avatar(entry: entry)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.system(size: settings.textSize.base, weight: .medium)).lineLimit(1)
                Text(entry.username.isEmpty ? (URL(string: entry.url)?.host ?? "—") : entry.username)
                    .font(.system(size: settings.textSize.base - 2))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if entry.favorite {
                Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(selected ? theme.selection : .clear))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? theme.accent.opacity(0.45) : .clear))
        .contentShape(Rectangle())
        .onTapGesture {
            if ClickTracker.shared.isDoubleClick("vault-\(entry.id)") {
                vm.controller?.pastePassword(entry)
            } else {
                vm.selectVaultEntry(entry.id)
            }
        }
        .contextMenu {
            Button("Şifreyi yapıştır") { vm.controller?.pastePassword(entry) }
            Button("Şifreyi kopyala") { vm.controller?.copySecret(entry.password, label: "Şifre") }
            Button("Kullanıcı adını kopyala") { vm.controller?.copyPlain(entry.username, label: "Kullanıcı adı") }
            Divider()
            Button("Düzenle") { vm.vaultDraft = entry }
            Button(entry.favorite ? "Favoriden çıkar" : "Favorilere ekle") { vault.toggleFavorite(entry.id) }
        }
    }
}

private struct FieldCard<Trailing: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String
    var mono = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.secondary)
                Text(value.isEmpty ? "—" : value)
                    .font(mono ? .system(size: 13.5, design: .monospaced) : .system(size: 13.5))
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border))
    }
}

private struct VaultDetail: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var vault: VaultStore
    @Environment(\.theme) private var theme
    let entry: VaultEntry
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Avatar(entry: entry, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                            if let host = entry.openableURL?.host {
                                Text(host).font(.system(size: 12)).foregroundStyle(theme.secondary)
                            }
                        }
                        Spacer()
                        IconButton(systemName: entry.favorite ? "star.fill" : "star", help: "Favori",
                                   tint: entry.favorite ? .yellow : nil) { vault.toggleFavorite(entry.id) }
                    }
                    .padding(.bottom, 6)

                    FieldCard(label: "KULLANICI ADI", value: entry.username) {
                        IconButton(systemName: "doc.on.doc", help: "Kopyala (⌘B)") {
                            vm.controller?.copyPlain(entry.username, label: "Kullanıcı adı")
                        }
                    }
                    FieldCard(label: "ŞİFRE", value: vm.revealPassword ? entry.password : String(repeating: "•", count: min(max(entry.password.count, 8), 18)), mono: true) {
                        HStack(spacing: 2) {
                            IconButton(systemName: vm.revealPassword ? "eye.slash" : "eye", help: "Göster / gizle") {
                                vm.revealPassword.toggle()
                                vault.touch()
                            }
                            IconButton(systemName: "doc.on.doc", help: "Kopyala (⌘C)") {
                                vm.controller?.copySecret(entry.password, label: "Şifre")
                            }
                        }
                    }
                    if !entry.url.isEmpty {
                        FieldCard(label: "WEB SİTESİ", value: entry.url) {
                            if let url = entry.openableURL {
                                IconButton(systemName: "arrow.up.right.square", help: "Tarayıcıda aç") {
                                    NSWorkspace.shared.open(url)
                                    vm.controller?.hide()
                                }
                            }
                        }
                    }
                    if !entry.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("NOTLAR").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.secondary)
                            Text(entry.notes).font(.system(size: 13)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border))
                    }
                    Text("Son güncelleme: \(RelativeTime.full.string(from: entry.updatedAt))")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondary)
                        .padding(.top, 4)
                }
                .padding(16)
            }
            Rectangle().fill(theme.border).frame(height: 1)
            HStack(spacing: 8) {
                PillButton(title: confirmDelete ? "Silmeyi onayla" : "Sil", systemImage: "trash", destructive: true) {
                    if confirmDelete {
                        vault.delete(entry.id)
                    } else {
                        confirmDelete = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmDelete = false }
                    }
                }
                Spacer()
                PillButton(title: "Düzenle", shortcut: "⌘E") { vm.vaultDraft = entry }
                PillButton(title: "Şifreyi yapıştır", shortcut: "↩", prominent: true) { vm.controller?.pastePassword(entry) }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
        }
    }
}

private struct VaultEditor: View {
    @EnvironmentObject var vm: PanelViewModel
    @Environment(\.theme) private var theme
    @State private var showPassword = true
    @FocusState private var focus: Field?

    enum Field { case title, username, password, url, notes }

    private var draft: Binding<VaultEntry> {
        // Yazarken kasa otomatik kilitlenmesin.
        Binding(get: { vm.vaultDraft ?? .blank() }, set: { vm.vaultDraft = $0; vm.vault.touch() })
    }

    private var isNew: Bool { !vm.vault.entries.contains { $0.id == draft.wrappedValue.id } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(isNew ? "Yeni kayıt" : "Kaydı düzenle").font(.system(size: 16, weight: .semibold))
                    field("Başlık", "ör. Gmail, Jira, Banka", text: draft.title, f: .title)
                    field("Kullanıcı adı / e-posta", "", text: draft.username, f: .username)
                    VStack(alignment: .leading, spacing: 5) {
                        label("Şifre")
                        HStack(spacing: 6) {
                            Group {
                                if showPassword {
                                    TextField("", text: draft.password)
                                } else {
                                    SecureField("", text: draft.password)
                                }
                            }
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, design: .monospaced))
                            .focused($focus, equals: .password)
                            .onSubmit(save)
                            IconButton(systemName: showPassword ? "eye.slash" : "eye", help: "Göster / gizle") { showPassword.toggle() }
                            IconButton(systemName: "dice", help: "Güçlü şifre üret") {
                                draft.wrappedValue.password = PasswordGenerator.make()
                                showPassword = true
                            }
                        }
                        .padding(.leading, 10)
                        .padding(.vertical, 3)
                        .background(box)
                        strengthBar
                    }
                    field("Web sitesi", "https://…", text: draft.url, f: .url)
                    VStack(alignment: .leading, spacing: 5) {
                        label("Notlar")
                        TextEditor(text: draft.notes)
                            .font(.system(size: 13))
                            .scrollContentBackground(.hidden)
                            .focused($focus, equals: .notes)
                            .frame(height: 70)
                            .padding(6)
                            .background(box)
                    }
                }
                .padding(16)
            }
            Rectangle().fill(theme.border).frame(height: 1)
            HStack(spacing: 8) {
                Spacer()
                PillButton(title: "Vazgeç", shortcut: "esc") { vm.vaultDraft = nil }
                PillButton(title: "Kaydet", shortcut: "⌘S", prominent: true, action: save)
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
        }
        .onAppear {
            showPassword = isNew
            DispatchQueue.main.async { focus = .title }
        }
    }

    private func save() {
        guard let d = vm.vaultDraft else { return }
        vm.controller?.saveDraft(d)
    }

    private var box: some View {
        RoundedRectangle(cornerRadius: 8).fill(theme.surface)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border))
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.secondary)
    }

    private func field(_ title: String, _ placeholder: String, text: Binding<String>, f: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            label(title)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($focus, equals: f)
                .onSubmit(save)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(box)
        }
    }

    private var strengthBar: some View {
        let s = PasswordGenerator.strength(of: draft.wrappedValue.password)
        let colors: [Color] = [.clear, .red, .orange, .green, .mint]
        return HStack(spacing: 6) {
            HStack(spacing: 3) {
                ForEach(1...4, id: \.self) { i in
                    Capsule().fill(i <= s.rawValue ? colors[s.rawValue] : theme.text.opacity(0.08)).frame(height: 4)
                }
            }
            .frame(width: 120)
            Text(s.title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.secondary)
        }
        .animation(.easeOut(duration: 0.2), value: s.rawValue)
    }
}
