import SwiftUI

struct RootView: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: ClipStore
    @EnvironmentObject var vault: VaultStore

    var body: some View {
        let theme = settings.theme
        VStack(spacing: 0) {
            HeaderBar().background(WindowDragArea())
            if vm.tab == .history { FilterBar().background(WindowDragArea()) }
            Rectangle().fill(theme.border).frame(height: 1)
            Group {
                if vm.tab == .history { HistoryView() } else { VaultView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(theme.border).frame(height: 1)
            FooterBar().background(WindowDragArea())
        }
        .background(theme.background.opacity(theme.backgroundOpacity))
        .overlay(RoundedRectangle(cornerRadius: PanelController.cornerRadius).strokeBorder(theme.border, lineWidth: 1))
        .overlay(alignment: .top) {
            if let toast = vm.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(theme.accent))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                    .padding(.top, 62)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.25), value: vm.toast)
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .environment(\.theme, theme)
        .font(.system(size: settings.textSize.base))
    }
}

private struct HeaderBar: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            TabSwitcher()
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.secondary)
                SearchField(text: $vm.query,
                            placeholder: vm.tab == .history ? "Geçmişte ara…  (görsellerdeki metin dahil)" : "Kasada ara…",
                            focusToken: vm.focusSearchToken, fontSize: settings.textSize.base,
                            textColor: theme.text, placeholderColor: theme.secondary.opacity(0.75))
                    .frame(height: 22)
                if !vm.query.isEmpty {
                    IconButton(systemName: "xmark.circle.fill", help: "Temizle", size: 12) { vm.query = "" }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.border))
            IconButton(systemName: "gearshape", help: "Ayarlar (⌘,)") { vm.controller?.openSettings() }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

private struct TabSwitcher: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var vault: VaultStore
    @Environment(\.theme) private var theme
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            tab(.history, "Geçmiş", "clock.arrow.circlepath")
            tab(.vault, "Kasa", vault.isLocked ? "lock.fill" : "lock.open.fill")
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.border))
    }

    private func tab(_ t: PanelTab, _ title: String, _ icon: String) -> some View {
        let active = vm.tab == t
        return Button {
            withAnimation(.spring(duration: 0.25)) { vm.tab = t }
            if t == .vault, vault.isLocked { vm.controller?.unlockVault() } else { vm.ensureVaultSelection() }
            vm.focusSearchToken += 1
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(active ? theme.onAccent : theme.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 7).fill(theme.accent)
                        .matchedGeometryEffect(id: "tab", in: ns)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct FilterBar: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var store: ClipStore
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ClipFilter.allCases) { f in
                let active = vm.filter == f
                Button {
                    vm.filter = f
                    vm.ensureSelection()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: f.icon).font(.system(size: 10, weight: .semibold))
                        Text(f.title).font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(active ? theme.accent : theme.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(active ? theme.accent.opacity(0.14) : Color.clear))
                    .overlay(Capsule().strokeBorder(active ? theme.accent.opacity(0.35) : theme.border))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }
}

private struct FooterBar: View {
    @EnvironmentObject var vm: PanelViewModel
    @EnvironmentObject var store: ClipStore
    @EnvironmentObject var vault: VaultStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            if vm.tab == .history {
                if vm.multi.isEmpty {
                    KeyHint(keys: "↩", label: "Yapıştır")
                    KeyHint(keys: "⌥↩", label: "Düz metin")
                    KeyHint(keys: "⌘1–9", label: "Hızlı")
                    KeyHint(keys: "⇧↑↓", label: "Çoklu seç")
                    KeyHint(keys: "⌘P", label: "Sabitle")
                } else {
                    KeyHint(keys: "↩", label: "\(vm.multi.count) öğeyi yapıştır")
                    KeyHint(keys: "⌘⌫", label: "Seçilenleri sil")
                    KeyHint(keys: "esc", label: "Seçimi bırak")
                }
            } else if !vault.isLocked && vm.vaultDraft != nil {
                Label("Form açıkken Qlip ekranda kalır; başka pencerelerden bilgi kopyalayabilirsin", systemImage: "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondary)
            } else if !vault.isLocked {
                KeyHint(keys: "↩", label: "Şifreyi yapıştır")
                KeyHint(keys: "⌘C", label: "Şifre")
                KeyHint(keys: "⌘B", label: "Kullanıcı adı")
                KeyHint(keys: "⌘N", label: "Yeni")
                KeyHint(keys: "⌘L", label: "Kilitle")
            } else {
                KeyHint(keys: "↩", label: "Kilidi aç")
            }
            Spacer(minLength: 8)
            if settings.paused {
                Label("Duraklatıldı", systemImage: "pause.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
            }
            KeyHint(keys: "⇥", label: vm.tab == .history ? "Kasa" : "Geçmiş")
            Text(vm.tab == .history ? "\(store.items.count) öğe" : (vault.isLocked ? "Kilitli" : "\(vault.entries.count) kayıt"))
                .font(.system(size: 11))
                .foregroundStyle(theme.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
    }
}
