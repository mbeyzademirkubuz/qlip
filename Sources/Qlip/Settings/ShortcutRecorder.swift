import AppKit
import Carbon.HIToolbox
import SwiftUI

final class HotKeyStatus: ObservableObject {
    static let shared = HotKeyStatus()
    @Published var mainFailed = false
    @Published var vaultFailed = false
}

struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    var allowsClear = false
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Kısayola bas…" : (shortcut?.displayString ?? "Atanmadı"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .frame(minWidth: 120)
            }
            .buttonStyle(.bordered)
            .tint(recording ? .accentColor : nil)
            if allowsClear, shortcut != nil, !recording {
                Button {
                    shortcut = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Kısayolu kaldır")
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if Int(e.keyCode) == kVK_Escape {
                stop()
                return nil
            }
            if let s = Shortcut(event: e) {
                shortcut = s
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            HotKeyCenter.shared.resume()
        }
    }
}
