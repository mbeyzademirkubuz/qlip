import AppKit
import Combine

enum JoinSeparator: String, CaseIterable, Identifiable {
    case newline, blankLine, space, comma, tab
    var id: String { rawValue }
    var title: String {
        switch self {
        case .newline: return "Yeni satır"
        case .blankLine: return "Boş satır"
        case .space: return "Boşluk"
        case .comma: return "Virgül"
        case .tab: return "Sekme"
        }
    }
    var value: String {
        switch self {
        case .newline: return "\n"
        case .blankLine: return "\n\n"
        case .space: return " "
        case .comma: return ", "
        case .tab: return "\t"
        }
    }
}

enum PanelSize: String, CaseIterable, Identifiable {
    case regular, large
    var id: String { rawValue }
    var title: String { self == .regular ? "Normal" : "Geniş" }
    var size: NSSize { self == .regular ? NSSize(width: 780, height: 500) : NSSize(width: 960, height: 620) }
}

enum TextSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: return "Küçük"
        case .medium: return "Orta"
        case .large: return "Büyük"
        }
    }
    var base: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 13
        case .large: return 14.5
        }
    }
}

// Tum kullanici ayarlari; UserDefaults'ta saklanir.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    /// Test kipinde ayarlar ayri bir alana yazilir; kullanicinin gercek ayarlari degismez.
    static let defaults: UserDefaults = Paths.isTestMode ? (UserDefaults(suiteName: "com.qlip.app.test") ?? .standard) : .standard
    private let d = AppSettings.defaults

    static let defaultIgnoredApps = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.lastpass.LastPass",
    ]

    @Published var themeID: String { didSet { d.set(themeID, forKey: "themeID") } }
    @Published var mainShortcut: Shortcut? { didSet { save(mainShortcut, "mainShortcut") } }
    @Published var vaultShortcut: Shortcut? { didSet { save(vaultShortcut, "vaultShortcut") } }
    @Published var maxItems: Int { didSet { d.set(maxItems, forKey: "maxItems") } }
    @Published var maxImageMB: Int { didSet { d.set(maxImageMB, forKey: "maxImageMB") } }
    @Published var pasteDirectly: Bool { didSet { d.set(pasteDirectly, forKey: "pasteDirectly") } }
    @Published var moveUsedToTop: Bool { didSet { d.set(moveUsedToTop, forKey: "moveUsedToTop") } }
    @Published var ocrEnabled: Bool { didSet { d.set(ocrEnabled, forKey: "ocrEnabled") } }
    @Published var autoUpdate: Bool { didSet { d.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var joinSeparator: JoinSeparator { didSet { d.set(joinSeparator.rawValue, forKey: "joinSeparator") } }
    @Published var vaultAutoLockMinutes: Int { didSet { d.set(vaultAutoLockMinutes, forKey: "vaultAutoLockMinutes") } }
    @Published var passwordClearSeconds: Int { didSet { d.set(passwordClearSeconds, forKey: "passwordClearSeconds") } }
    @Published var ignoredBundleIDs: [String] { didSet { d.set(ignoredBundleIDs, forKey: "ignoredBundleIDs") } }
    @Published var paused: Bool { didSet { d.set(paused, forKey: "paused") } }
    @Published var panelSize: PanelSize { didSet { d.set(panelSize.rawValue, forKey: "panelSize") } }
    @Published var textSize: TextSize { didSet { d.set(textSize.rawValue, forKey: "textSize") } }
    @Published var showPreview: Bool { didSet { d.set(showPreview, forKey: "showPreview") } }
    @Published var hasOnboarded: Bool { didSet { d.set(hasOnboarded, forKey: "hasOnboarded") } }

    private init() {
        d.register(defaults: [
            "themeID": "system",
            "maxItems": 500,
            "maxImageMB": 300,
            "pasteDirectly": true,
            "moveUsedToTop": true,
            "ocrEnabled": true,
            "autoUpdate": true,
            "joinSeparator": JoinSeparator.newline.rawValue,
            "vaultAutoLockMinutes": 5,
            "passwordClearSeconds": 30,
            "ignoredBundleIDs": AppSettings.defaultIgnoredApps,
            "paused": false,
            "panelSize": PanelSize.regular.rawValue,
            "textSize": TextSize.medium.rawValue,
            "showPreview": true,
            "hasOnboarded": false,
        ])
        themeID = d.string(forKey: "themeID") ?? "system"
        if d.object(forKey: "mainShortcut") == nil {
            mainShortcut = .defaultMain
        } else {
            mainShortcut = AppSettings.load(d, "mainShortcut")
        }
        vaultShortcut = AppSettings.load(d, "vaultShortcut")
        maxItems = d.integer(forKey: "maxItems")
        maxImageMB = d.integer(forKey: "maxImageMB")
        pasteDirectly = d.bool(forKey: "pasteDirectly")
        moveUsedToTop = d.bool(forKey: "moveUsedToTop")
        ocrEnabled = d.bool(forKey: "ocrEnabled")
        autoUpdate = d.bool(forKey: "autoUpdate")
        joinSeparator = JoinSeparator(rawValue: d.string(forKey: "joinSeparator") ?? "") ?? .newline
        vaultAutoLockMinutes = d.integer(forKey: "vaultAutoLockMinutes")
        passwordClearSeconds = d.integer(forKey: "passwordClearSeconds")
        ignoredBundleIDs = d.stringArray(forKey: "ignoredBundleIDs") ?? AppSettings.defaultIgnoredApps
        paused = d.bool(forKey: "paused")
        panelSize = PanelSize(rawValue: d.string(forKey: "panelSize") ?? "") ?? .regular
        textSize = TextSize(rawValue: d.string(forKey: "textSize") ?? "") ?? .medium
        showPreview = d.bool(forKey: "showPreview")
        hasOnboarded = d.bool(forKey: "hasOnboarded")
    }

    var theme: Theme { Theme.by(id: themeID) }

    private func save(_ s: Shortcut?, _ key: String) {
        if let s, let data = try? JSONEncoder().encode(s) {
            d.set(data, forKey: key)
        } else {
            // "nil" ile "hic ayarlanmamis" ayrimi icin bos veri yazilir.
            d.set(Data(), forKey: key)
        }
    }

    private static func load(_ d: UserDefaults, _ key: String) -> Shortcut? {
        guard let data = d.data(forKey: key), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(Shortcut.self, from: data)
    }
}
