import AppKit
import Combine
import Foundation

/// Qlip'i kendiliginden gunceller. Surum bilgisi (Casks/qlip.rb) ve DMG (releases/), derlemede Info.plist'e
/// yazilan git deposundan (QlipUpdateRemote) git ile alinir. Kaynak tanimli olmayan derlemelerde otomatik
/// guncelleme kapalidir.
/// - Homebrew kurulumu: tap git ile cekilir, "brew upgrade --cask qlip" calistirilir.
/// - Diger kurulumlar (DMG): "git archive" ile yalnizca tarif ve yeni DMG indirilir; icindeki uygulamanin
///   imzasi calisan uygulamanin imzasiyla ayni degilse kurulmaz. Qlip kapanir, kucuk bir betik yeni
///   uygulamayi eskisinin yerine koyup yeniden acar.
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Mode: Equatable {
        case brew
        case direct
        case unavailable(String)
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case installing(String)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    private(set) lazy var mode: Mode = detectMode()
    @Published private(set) var lastCheck: Date?

    /// Guncelleme kaynagi derleme sirasinda Info.plist'e yazilir (scripts/build-app.sh, scripts/dist.env).
    private static func info(_ key: String) -> String? {
        guard let v = Bundle.main.infoDictionary?[key] as? String, !v.isEmpty else { return nil }
        return v
    }
    private let remote = Updater.info("QlipUpdateRemote")
    private let branch = Updater.info("QlipUpdateBranch") ?? "main"
    /// "kullanici/depo" bicimindeki tap adi; Homebrew onu "kullanici/homebrew-depo" klasorune koyar.
    private let tap: String? = Updater.info("QlipUpdateTap").map { t in
        let parts = t.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return t }
        return parts[1].hasPrefix("homebrew-") ? t : "\(parts[0])/homebrew-\(parts[1])"
    }
    private var timer: Timer?
    private weak var settings: AppSettings?
    private var cancellables = Set<AnyCancellable>()
    private let queue = DispatchQueue(label: "qlip.updater", qos: .utility)

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    // MARK: - Homebrew konumlari

    private lazy var brewPath: String? = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    private var brewPrefix: String? {
        brewPath.map { URL(fileURLWithPath: $0).deletingLastPathComponent().deletingLastPathComponent().path }
    }

    /// Tap klasoru: Apple Silicon'da /opt/homebrew/Library/Taps, Intel'de /usr/local/Homebrew/Library/Taps.
    private var tapPath: String? {
        guard let prefix = brewPrefix, let tap else { return nil }
        return ["\(prefix)/Library/Taps/\(tap)", "\(prefix)/Homebrew/Library/Taps/\(tap)"]
            .first { FileManager.default.fileExists(atPath: "\($0)/.git") }
    }

    /// Qlip Homebrew ile mi kurulu (Caskroom'da kaydi ve tap'i var mi)?
    var isBrewInstall: Bool {
        guard let prefix = brewPrefix, tapPath != nil else { return false }
        return FileManager.default.fileExists(atPath: "\(prefix)/Caskroom/qlip")
    }

    var isAvailable: Bool {
        if case .unavailable = mode { return false }
        return true
    }

    /// Gercek git (Xcode ya da Komut Satiri Araclari). /usr/bin/git araclar yokken kurulum penceresi actigi
    /// icin dogrudan kullanilmaz.
    private lazy var gitPath: String? = {
        var candidates = ["/Library/Developer/CommandLineTools/usr/bin/git"]
        let sel = run("/usr/bin/xcode-select", ["-p"])
        if sel.ok {
            let dev = sel.out.trimmingCharacters(in: .whitespacesAndNewlines)
            if !dev.isEmpty { candidates.insert("\(dev)/usr/bin/git", at: 0) }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    private var bundleURL: URL { Bundle.main.bundleURL }

    private func detectMode() -> Mode {
        guard remote != nil else { return .unavailable("Bu derlemede güncelleme kaynağı tanımlı değil.") }
        if isBrewInstall { return .brew }
        guard gitPath != nil else { return .unavailable("Bunun için Xcode Komut Satırı Araçları gerekli (Terminal: xcode-select --install).") }
        let parent = bundleURL.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent),
              FileManager.default.isWritableFile(atPath: bundleURL.path) else {
            return .unavailable("Qlip'in bulunduğu klasöre yazma izni yok.")
        }
        return .direct
    }

    private var logURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Qlip")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("update.log")
    }

    // MARK: - Zamanlama

    func start(settings: AppSettings) {
        self.settings = settings
        log("baslangic: surum \(currentVersion), kip \(mode)")
        guard isAvailable else { return }
        // Acilistan kisa sure sonra, sonra 6 saatte bir denetle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in self?.autoCheck() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.autoCheck() }
    }

    private func autoCheck() {
        guard settings?.autoUpdate == true else { return }
        check(installIfNewer: true)
    }

    // MARK: - Denetim

    /// Uzak tap'teki surumu okur. installIfNewer ise yeni surumu kurar.
    func check(installIfNewer: Bool) {
        guard isAvailable else { return }
        if case .checking = status { return }
        if case .installing = status { return }
        status = .checking
        let current = currentVersion
        queue.async { [weak self] in
            guard let self else { return }
            let fetch = self.fetchCask()
            let remote = fetch.ok ? Self.parseVersion(cask: fetch.out) : nil
            DispatchQueue.main.async {
                self.lastCheck = Date()
                guard let remote else {
                    self.status = .failed(fetch.ok ? "Sürüm okunamadı" : "Güncelleme deposuna bağlanılamadı")
                    self.log("denetim basarisiz: \(fetch.err)")
                    return
                }
                self.log("denetim: kurulu \(current), depoda \(remote)")
                guard Self.isNewer(remote, than: current) else {
                    self.status = .upToDate
                    return
                }
                self.status = .available(remote)
                if installIfNewer { self.install(remote) }
            }
        }
    }

    /// Yeni surumu kurar: Qlip kapanir, Homebrew gunceller, Qlip yeniden acilir.
    func install(_ version: String) {
        // Kullanici paneli kullanirken kesme; biraz sonra yeniden dene.
        if AppDelegate.shared?.isPanelVisible == true {
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.install(version) }
            return
        }
        switch mode {
        case .brew: installWithBrew(version)
        case .direct: installDirect(version)
        case .unavailable: break
        }
    }

    // MARK: - Homebrew kipi

    private func installWithBrew(_ version: String) {
        guard let brewPath, let tapPath else { return }
        status = .installing(version)
        log("guncelleme basliyor: \(currentVersion) -> \(version)")
        let script = """
        sleep 2
        /usr/bin/git -C "$2" pull --ff-only --quiet origin
        HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 "$1" upgrade --cask qlip
        echo "brew cikis kodu: $?"
        /usr/bin/open -b com.qlip.app
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "qlip-update", brewPath, tapPath]
        var env = ProcessInfo.processInfo.environment
        env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=20"
        p.environment = env
        if let h = try? FileHandle(forWritingTo: ensureLog()) {
            h.seekToEndOfFile()
            p.standardOutput = h
            p.standardError = h
        }
        do {
            try p.run()
        } catch {
            status = .failed("Güncelleme başlatılamadı")
            log("baslatilamadi: \(error.localizedDescription)")
            return
        }
        HUD.shared.show("Qlip \(version) sürümüne güncelleniyor…", icon: "arrow.down.circle.fill")
        // Betik Qlip'ten bagimsiz calismaya devam eder; brew uygulamayi degistirmeden once kapan.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSApp.terminate(nil) }
    }

    // MARK: - Dogrudan kip (DMG kurulumu)

    /// Depodaki Homebrew tarifini (surum bilgisi) okur.
    private func fetchCask() -> (ok: Bool, out: String, err: String) {
        switch mode {
        case .brew:
            guard let tapPath else { return (false, "", "tap yok") }
            let fetch = run("/usr/bin/git", ["-C", tapPath, "fetch", "--quiet", "origin"])
            guard fetch.ok else { return fetch }
            return run("/usr/bin/git", ["-C", tapPath, "show", "FETCH_HEAD:Casks/qlip.rb"])
        case .direct:
            guard let gitPath, let remote else { return (false, "", "git ya da kaynak yok") }
            return run("/bin/sh", ["-c", "set -o pipefail; \"$0\" archive --remote=\"$1\" \"$2\" Casks/qlip.rb | /usr/bin/tar -xOf -",
                                   gitPath, remote, branch])
        case .unavailable:
            return (false, "", "kullanilamaz")
        }
    }

    private func installDirect(_ version: String) {
        guard let gitPath else { return }
        status = .installing(version)
        log("dogrudan guncelleme basliyor: \(currentVersion) -> \(version)")
        let bundle = bundleURL
        let staged = bundle.deletingLastPathComponent().appendingPathComponent(".Qlip-guncelleme.app")
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.prepareDirect(version: version, git: gitPath, staged: staged)
            DispatchQueue.main.async {
                guard result == nil else {
                    self.status = .failed(result ?? "Güncelleme hazırlanamadı")
                    self.log("dogrudan guncelleme basarisiz: \(result ?? "")")
                    try? FileManager.default.removeItem(at: staged)
                    return
                }
                self.swapAndRelaunch(staged: staged, bundle: bundle, version: version)
            }
        }
    }

    /// Yeni DMG'yi indirir, icindeki uygulamayi dogrular ve Qlip'in yanina hazirlar. Hata metni ya da nil doner.
    private func prepareDirect(version: String, git: String, staged: URL) -> String? {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("qlip-update-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }
        do { try fm.createDirectory(at: tmp, withIntermediateDirectories: true) } catch { return "Geçici klasör açılamadı" }

        guard let remote else { return "Güncelleme kaynağı tanımlı değil" }
        let dmgName = "releases/Qlip-\(version).dmg"
        let get = run("/bin/sh", ["-c", "set -o pipefail; \"$0\" archive --remote=\"$1\" \"$2\" \"$3\" | /usr/bin/tar -xf - -C \"$4\"",
                                  git, remote, branch, dmgName, tmp.path])
        let dmg = tmp.appendingPathComponent(dmgName)
        guard get.ok, fm.fileExists(atPath: dmg.path) else { return "Yeni sürüm indirilemedi" }

        let mount = tmp.appendingPathComponent("mnt")
        try? fm.createDirectory(at: mount, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path]).ok else {
            return "Disk görüntüsü açılamadı"
        }
        defer { _ = run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }

        let newApp = mount.appendingPathComponent("Qlip.app")
        // Imza dogrulamasi: saglam olmali ve calisan uygulamayla ayni kimlikle (ayni sertifika) imzali olmali.
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]).ok else { return "Yeni sürümün imzası geçersiz" }
        guard let mine = designatedRequirement(bundleURL.path), let theirs = designatedRequirement(newApp.path), mine == theirs else {
            return "Yeni sürüm farklı bir imzayla imzalanmış, kurulmadı"
        }
        let plist = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
        guard plist?["CFBundleShortVersionString"] as? String == version else { return "İndirilen sürüm beklenenden farklı" }

        try? fm.removeItem(at: staged)
        guard run("/usr/bin/ditto", [newApp.path, staged.path]).ok else { return "Yeni sürüm kopyalanamadı" }
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staged.path])
        return nil
    }

    private func designatedRequirement(_ path: String) -> String? {
        let r = run("/usr/bin/codesign", ["-d", "-r-", path])
        let text = r.out + r.err
        return text.split(separator: "\n").first { $0.hasPrefix("designated =>") }.map(String.init)
    }

    /// Qlip kapandiktan sonra hazirlanan uygulamayi eskisinin yerine koyup yeniden acan betigi baslatir.
    private func swapAndRelaunch(staged: URL, bundle: URL, version: String) {
        let script = """
        while /bin/kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$3.eski"
        if mv "$3" "$3.eski" && mv "$2" "$3"; then
            rm -rf "$3.eski"
            echo "kuruldu"
        else
            [ -d "$3" ] || mv "$3.eski" "$3"
            rm -rf "$2"
            echo "degistirilemedi, eski surum korundu"
        fi
        /usr/bin/open "$3"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "qlip-update", String(ProcessInfo.processInfo.processIdentifier), staged.path, bundle.path]
        if let h = try? FileHandle(forWritingTo: ensureLog()) {
            h.seekToEndOfFile()
            p.standardOutput = h
            p.standardError = h
        }
        do {
            try p.run()
        } catch {
            status = .failed("Güncelleme başlatılamadı")
            try? FileManager.default.removeItem(at: staged)
            return
        }
        HUD.shared.show("Qlip \(version) sürümüne güncelleniyor…", icon: "arrow.down.circle.fill")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSApp.terminate(nil) }
    }

    // MARK: - Yardimcilar

    static func parseVersion(cask: String) -> String? {
        for line in cask.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("version ") else { continue }
            return t.dropFirst("version ".count).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        return nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func run(_ path: String, _ args: [String]) -> (ok: Bool, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=20"
        env["GIT_TERMINAL_PROMPT"] = "0"
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return (false, "", error.localizedDescription) }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }

    private func ensureLog() -> URL {
        let url = logURL
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        return url
    }

    private func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        if let h = try? FileHandle(forWritingTo: ensureLog()) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        }
    }
}
