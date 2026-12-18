import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Genel", systemImage: "gearshape") }
            AppearanceSettings().tabItem { Label("Görünüm", systemImage: "paintpalette") }
            HistorySettings().tabItem { Label("Geçmiş", systemImage: "clock.arrow.circlepath") }
            VaultSettings().tabItem { Label("Kasa", systemImage: "lock") }
            AboutView().tabItem { Label("Hakkında", systemImage: "info.circle") }
        }
        .frame(width: 640, height: 560)
    }
}

// MARK: - Genel

private struct GeneralSettings: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var hotkeys = HotKeyStatus.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Kısayollar") {
                LabeledContent("Qlip'i aç") {
                    ShortcutRecorder(shortcut: $settings.mainShortcut)
                }
                if hotkeys.mainFailed {
                    Text("Bu kısayol başka bir uygulama tarafından kullanılıyor. Farklı bir kısayol seç.")
                        .font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Doğrudan kasayı aç") {
                    ShortcutRecorder(shortcut: $settings.vaultShortcut, allowsClear: true)
                }
                if hotkeys.vaultFailed {
                    Text("Bu kısayol başka bir uygulama tarafından kullanılıyor.").font(.caption).foregroundStyle(.red)
                }
                Text("Not: ⌘⇧V bazı uygulamalarda (Chrome, Slack) \"biçimsiz yapıştır\" kısayoludur; Qlip açıkken onu devralır. İstersen ⌥⌘V ya da ⌃⌥V gibi bir kısayol seçebilirsin.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Davranış") {
                Toggle("Seçince doğrudan yapıştır", isOn: $settings.pasteDirectly)
                Text("Kapalıysa öğe sadece panoya kopyalanır, ⌘V ile kendin yapıştırırsın.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Kullanılan öğeyi en üste taşı", isOn: $settings.moveUsedToTop)
                Toggle("Panoyu izlemeyi duraklat", isOn: $settings.paused)
                Toggle("Mac açılınca başlat", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { setLaunchAtLogin(launchAtLogin) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("İzinler") {
                AccessibilityRow()
            }
            Section("Güncelleme") {
                UpdateRow()
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Ayarlanamadı: \(error.localizedDescription). Uygulamanın Applications klasöründe olduğundan emin ol."
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct UpdateRow: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject var updater = Updater.shared

    var body: some View {
        switch updater.mode {
        case .unavailable(let reason):
            Text("Otomatik güncelleme bu Mac'te kullanılamıyor. \(reason)")
                .font(.caption).foregroundStyle(.secondary)
        default:
            Toggle("Güncellemeleri otomatik kur", isOn: $settings.autoUpdate)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sürüm \(updater.currentVersion)").font(.system(size: 13, weight: .medium))
                    Text(statusText).font(.caption).foregroundStyle(statusColor)
                }
                Spacer()
                switch updater.status {
                case .available(let v):
                    Button("\(v) sürümünü kur") { updater.install(v) }
                case .checking, .installing:
                    ProgressView().controlSize(.small)
                default:
                    Button("Şimdi denetle") { updater.check(installIfNewer: false) }
                }
            }
            Text("Açılışta ve 6 saatte bir yeni sürüm denetlenir. Varsa Qlip kendini günceller ve yeniden açılır.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch updater.status {
        case .idle: return updater.lastCheck == nil ? "Henüz denetlenmedi" : "Güncel"
        case .checking: return "Denetleniyor…"
        case .upToDate: return "Güncel"
        case .available(let v): return "Yeni sürüm var: \(v)"
        case .installing(let v): return "\(v) kuruluyor…"
        case .failed(let m): return m
        }
    }

    private var statusColor: Color {
        switch updater.status {
        case .available: return .orange
        case .failed: return .red
        default: return .secondary
        }
    }
}

private struct AccessibilityRow: View {
    @State private var trusted = Paster.isTrusted
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: trusted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(trusted ? .green : .orange)
                .font(.system(size: 18))
            VStack(alignment: .leading, spacing: 3) {
                Text(trusted ? "Erişilebilirlik izni verildi" : "Erişilebilirlik izni gerekli")
                    .font(.system(size: 13, weight: .medium))
                Text(trusted ? "Seçtiğin öğe doğrudan önceki uygulamaya yapıştırılır." : "Seçtiğin öğeyi doğrudan önceki uygulamaya yapıştırmak için gerekir. İzin yoksa Qlip öğeyi sadece kopyalar. Listede Qlip açık görünse bile bu uyarı duruyorsa \"İzin ver\"e bas: eski kayıt temizlenip izin yeniden sorulur.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !trusted {
                Button("İzin ver") {
                    Paster.resetTrustAndPrompt()
                }
            }
        }
        .onReceive(timer) { _ in trusted = Paster.isTrusted }
    }
}

// MARK: - Gorunum

private struct AppearanceSettings: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Form {
            Section("Tema") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(Theme.all) { theme in
                        ThemeCard(theme: theme, selected: settings.themeID == theme.id)
                            .onTapGesture { settings.themeID = theme.id }
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Panel") {
                Picker("Boyut", selection: $settings.panelSize) {
                    ForEach(PanelSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Yazı boyutu", selection: $settings.textSize) {
                    ForEach(TextSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Önizleme bölmesini göster", isOn: $settings.showPreview)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ThemeCard: View {
    let theme: Theme
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(theme.id == "system"
                          ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xF4F4F6), Color(hex: 0x1C1C1E)], startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(theme.background))
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Capsule().fill(theme.id == "system" ? Color.accentColor : theme.accent).frame(width: 22, height: 7)
                        Capsule().fill((theme.id == "system" ? Color.gray : theme.secondary).opacity(0.5)).frame(width: 14, height: 7)
                    }
                    RoundedRectangle(cornerRadius: 3).fill((theme.id == "system" ? Color.accentColor : theme.accent).opacity(0.3)).frame(height: 9)
                    RoundedRectangle(cornerRadius: 3).fill((theme.id == "system" ? Color.gray : theme.text).opacity(0.18)).frame(width: 50, height: 6)
                    RoundedRectangle(cornerRadius: 3).fill((theme.id == "system" ? Color.gray : theme.text).opacity(0.18)).frame(width: 38, height: 6)
                }
                .padding(9)
            }
            .frame(height: 70)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1))
            Text(theme.name).font(.system(size: 11.5, weight: selected ? .semibold : .regular))
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Gecmis

private struct HistorySettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: ClipStore
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("Saklama") {
                Picker("En fazla öğe", selection: $settings.maxItems) {
                    ForEach([100, 250, 500, 1000, 2500, 5000], id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Görseller için en fazla alan", selection: $settings.maxImageMB) {
                    ForEach([100, 300, 500, 1000, 2000], id: \.self) { Text($0 >= 1000 ? "\($0 / 1000) GB" : "\($0) MB").tag($0) }
                }
                Text("Sabitlenen öğeler bu sınırlardan etkilenmez. Şu an \(store.items.count) öğe, görseller \(ByteCountFormatter.string(fromByteCount: Int64(store.totalImageBytes), countStyle: .file)).")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Görsellerdeki metni tanı (aranabilir yap)", isOn: $settings.ocrEnabled)
                Picker("Çoklu seçimde ayırıcı", selection: $settings.joinSeparator) {
                    ForEach(JoinSeparator.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Kaydedilmeyen uygulamalar") {
                IgnoredAppsList()
                Text("Bu uygulamalardan kopyalananlar geçmişe eklenmez. Şifre yöneticilerinin gizli kopyaları zaten hiç kaydedilmez.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Button("Geçmişi temizle…", role: .destructive) { confirmClear = true }
                    Spacer()
                    Button("Veri klasörünü göster") { NSWorkspace.shared.activateFileViewerSelecting([Paths.database]) }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.maxItems) { prune() }
        .onChange(of: settings.maxImageMB) { prune() }
        .alert("Geçmiş temizlensin mi?", isPresented: $confirmClear) {
            Button("Sabitlenenler hariç temizle", role: .destructive) { store.clear(keepPinned: true) }
            Button("Hepsini temizle", role: .destructive) { store.clear(keepPinned: false) }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu işlem geri alınamaz. Kasadaki şifreler etkilenmez.")
        }
    }

    private func prune() {
        store.prune(maxItems: settings.maxItems, maxImageBytes: settings.maxImageMB * 1024 * 1024)
    }
}

private struct IgnoredAppsList: View {
    @EnvironmentObject var settings: AppSettings
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            List(selection: $selection) {
                ForEach(settings.ignoredBundleIDs, id: \.self) { id in
                    HStack(spacing: 8) {
                        if let icon = AppIcons.icon(bundleID: id) {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 18, height: 18)
                        }
                        Text(AppIcons.name(bundleID: id))
                        Spacer()
                        Text(id).font(.caption).foregroundStyle(.tertiary)
                    }
                    .tag(id)
                }
            }
            .frame(height: 130)
            HStack(spacing: 4) {
                Button { addApp() } label: { Image(systemName: "plus") }
                Button {
                    if let selection { settings.ignoredBundleIDs.removeAll { $0 == selection } }
                } label: { Image(systemName: "minus") }
                .disabled(selection == nil)
            }
            .buttonStyle(.borderless)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let id = Bundle(url: url)?.bundleIdentifier, !settings.ignoredBundleIDs.contains(id) {
                    settings.ignoredBundleIDs.append(id)
                }
            }
        }
    }
}

// MARK: - Kasa

private struct VaultSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vault: VaultStore
    @State private var passwordSheet: PasswordSheetMode?
    @State private var pendingImport: Data?
    @State private var message: String?
    @State private var confirmReset = false

    enum PasswordSheetMode: Identifiable {
        case export, importBackup
        var id: Int { self == .export ? 0 : 1 }
    }

    var body: some View {
        Form {
            Section("Güvenlik") {
                Picker("Otomatik kilitle", selection: $settings.vaultAutoLockMinutes) {
                    Text("1 dakika").tag(1)
                    Text("5 dakika").tag(5)
                    Text("15 dakika").tag(15)
                    Text("1 saat").tag(60)
                    Text("Hiçbir zaman").tag(0)
                }
                Picker("Kopyalanan şifreyi panodan sil", selection: $settings.passwordClearSeconds) {
                    Text("15 saniye").tag(15)
                    Text("30 saniye").tag(30)
                    Text("1 dakika").tag(60)
                    Text("2 dakika").tag(120)
                    Text("Silme").tag(0)
                }
                Text("Kasa AES-256-GCM ile şifrelenir; anahtarı bu Mac'in Anahtar Zinciri'nde durur ve açmak için Touch ID ya da Mac parolan istenir. Ekran kilitlenince veya Mac uyuyunca kasa kilitlenir. Kopyalanan şifreler pano geçmişine yazılmaz.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Yedekleme ve taşıma") {
                HStack {
                    Button("Şifreli yedek al…") { withUnlock { passwordSheet = .export } }
                    Button("Yedekten geri yükle…") { chooseBackup() }
                }
                Button("Tarayıcıdan / şifre yöneticisinden içe aktar (CSV)…") { withUnlock { importCSV() } }
                Text("Yedek dosyası (.qlipvault) belirlediğin parolayla şifrelenir; başka bir Mac'e taşımak için kullanabilirsin. CSV: Chrome, Safari, Firefox, 1Password ve Bitwarden dışa aktarımlarını tanır.")
                    .font(.caption).foregroundStyle(.secondary)
                if let message {
                    Text(message).font(.caption).foregroundStyle(.green)
                }
                if let err = vault.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                HStack {
                    Text(vault.isLocked ? "Kasa kilitli" : "Kasa açık · \(vault.entries.count) kayıt")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if vault.isLocked {
                        Button("Kilidi aç") { vault.unlock() }
                    } else {
                        Button("Kilitle") { vault.lock() }
                    }
                    Button("Kasayı sıfırla…", role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $passwordSheet) { mode in
            PasswordPrompt(isExport: mode == .export) { password in
                passwordSheet = nil
                guard let password else { return }
                if mode == .export { export(password) } else { importBackup(password) }
            }
        }
        .alert("Kasa sıfırlansın mı?", isPresented: $confirmReset) {
            Button("Kalıcı olarak sil", role: .destructive) { vault.reset(); message = "Kasa sıfırlandı." }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Tüm kayıtlar ve kasa anahtarı silinir. Bu işlem geri alınamaz; önce yedek almanı öneririm.")
        }
    }

    private func withUnlock(_ action: @escaping () -> Void) {
        message = nil
        if !vault.isLocked { action(); return }
        vault.unlock { ok in if ok { action() } }
    }

    private func export(_ password: String) {
        do {
            let data = try vault.exportData(password: password)
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Qlip Kasa Yedeği.qlipvault"
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                message = "Yedek kaydedildi: \(url.lastPathComponent)"
            }
        } catch {
            vault.lastError = error.localizedDescription
        }
    }

    private func chooseBackup() {
        message = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "qlipvault") ?? .data, .json]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        withUnlock {
            pendingImport = data
            passwordSheet = .importBackup
        }
    }

    private func importBackup(_ password: String) {
        guard let data = pendingImport else { return }
        pendingImport = nil
        do {
            let n = try vault.importData(data, password: password)
            message = n > 0 ? "\(n) kayıt içe aktarıldı." : "Yeni kayıt bulunamadı (hepsi zaten var)."
        } catch {
            vault.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let n = vault.importCSV(text)
        message = n > 0
            ? "\(n) kayıt içe aktarıldı. CSV dosyası şifreleri düz metin olarak içerir; silmeni öneririm."
            : "CSV'de içe aktarılacak kayıt bulunamadı (başlık satırında 'password' sütunu olmalı)."
    }
}

private struct PasswordPrompt: View {
    let isExport: Bool
    let done: (String?) -> Void
    @State private var password = ""
    @State private var confirm = ""

    private var valid: Bool {
        isExport ? (password.count >= 8 && password == confirm) : !password.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isExport ? "Yedek parolası belirle" : "Yedek parolasını gir").font(.headline)
            Text(isExport
                 ? "Bu parola yedeği açmak için gerekecek. Unutursan yedek açılamaz. En az 8 karakter."
                 : "Yedeği alırken belirlediğin parola.")
                .font(.caption).foregroundStyle(.secondary)
            SecureField("Parola", text: $password).textFieldStyle(.roundedBorder)
            if isExport {
                SecureField("Parolayı tekrar gir", text: $confirm).textFieldStyle(.roundedBorder)
                if !confirm.isEmpty && password != confirm {
                    Text("Parolalar eşleşmiyor").font(.caption).foregroundStyle(.red)
                }
            }
            HStack {
                Spacer()
                Button("Vazgeç") { done(nil) }.keyboardShortcut(.cancelAction)
                Button(isExport ? "Yedeği oluştur" : "Geri yükle") { done(password) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

// MARK: - Hakkinda

private struct AboutView: View {
    @EnvironmentObject var settings: AppSettings
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "geliştirme"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            VStack(spacing: 3) {
                Text("Qlip").font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Sürüm \(version)").font(.caption).foregroundStyle(.secondary)
            }
            Text("Pano geçmişi, ekran görüntüleri ve şifre kasası tek kısayolda.")
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                row(settings.mainShortcut?.displayString ?? "—", "Qlip'i aç / kapat")
                row("↑ ↓", "Gezin")
                row("↩", "Yapıştır (kasada: şifreyi yapıştır)")
                row("⌥↩", "Düz metin olarak yapıştır")
                row("⌘1 … ⌘9", "Sıradaki öğeyi hemen yapıştır")
                row("⇧↑↓  /  ⌘-tık", "Çoklu seçim, sırayla yapıştır")
                row("⌘C  ·  ⌘P  ·  ⌘⌫", "Kopyala · Sabitle · Sil")
                row("⇥", "Geçmiş ↔ Kasa")
                row("⌘N · ⌘E · ⌘B · ⌘L", "Kasa: yeni · düzenle · kullanıcı adı · kilitle")
            }
            .font(.system(size: 12))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    private func row(_ keys: String, _ text: String) -> some View {
        GridRow {
            Text(keys).font(.system(size: 12, weight: .semibold, design: .rounded))
            Text(text).foregroundStyle(.secondary)
        }
    }
}
