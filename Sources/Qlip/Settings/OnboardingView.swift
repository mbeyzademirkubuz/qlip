import AppKit
import Combine
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var settings: AppSettings
    let onDone: () -> Void
    @State private var trusted = Paster.isTrusted
    private let timer = Timer.publish(every: 1.2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
            VStack(spacing: 5) {
                Text("Qlip'e hoş geldin").font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Kopyaladığın her şey artık tek kısayol uzağında.").foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                card("keyboard", "Kısayolla aç",
                     "\(settings.mainShortcut?.displayString ?? "⌘⇧V") ile geçmişi aç, ↩ ile yapıştır. Birden fazla öğeyi ⇧↑↓ ile seçip tek seferde yapıştırabilirsin.")
                card("camera.viewfinder", "Ekran görüntüleri",
                     "⌘⇧5 / ⌘⇧4 ile alırken \"Panoya kopyala\" seç ya da Control tuşuna basılı tut; görüntü Qlip'e düşer, içindeki metin de aranabilir olur.")
                card("lock.shield", "Şifre kasası",
                     "Hesap şifrelerini şifreli kasada tut. Touch ID ya da Mac parolanla açılır, kopyalanan şifre panodan kendiliğinden silinir.")
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: trusted ? "checkmark.seal.fill" : "hand.raised.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(trusted ? .green : .orange)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trusted ? "Doğrudan yapıştırma hazır" : "Doğrudan yapıştırma için izin ver")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik'te Qlip'i aç. İzin vermezsen Qlip seçtiğini kopyalar, ⌘V ile yapıştırırsın.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if !trusted {
                        Button("İzin ver") {
                            Paster.resetTrustAndPrompt()
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(trusted ? 0 : 0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
            }
            Button {
                settings.hasOnboarded = true
                onDone()
            } label: {
                Text("Başla").font(.system(size: 13, weight: .semibold)).frame(width: 160)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 520)
        .onReceive(timer) { _ in trusted = Paster.isTrusted }
    }

    private func card(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 19)).foregroundStyle(Color.accentColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.035)))
    }
}
