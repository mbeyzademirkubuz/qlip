import Foundation

enum PasswordGenerator {
    // Karisan karakterler (0/O, 1/l/I) cikarildi.
    private static let lower = Array("abcdefghijkmnopqrstuvwxyz")
    private static let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
    private static let digits = Array("23456789")
    private static let symbols = Array("!@#$%&*-_=+?.")

    static func make(length: Int = 20, useSymbols: Bool = true) -> String {
        var rng = SystemRandomNumberGenerator()
        var pools = [lower, upper, digits]
        if useSymbols { pools.append(symbols) }
        let all = pools.flatMap { $0 }
        var chars = pools.map { $0.randomElement(using: &rng)! }
        while chars.count < max(length, pools.count) {
            chars.append(all.randomElement(using: &rng)!)
        }
        chars.shuffle(using: &rng)
        return String(chars)
    }

    enum Strength: Int {
        case empty, weak, fair, strong, excellent
        var title: String {
            switch self {
            case .empty: return ""
            case .weak: return "Zayıf"
            case .fair: return "Orta"
            case .strong: return "Güçlü"
            case .excellent: return "Çok güçlü"
            }
        }
    }

    /// Kaba entropi tahmini (karakter havuzu x uzunluk).
    static func strength(of password: String) -> Strength {
        guard !password.isEmpty else { return .empty }
        var pool = 0
        if password.contains(where: \.isLowercase) { pool += 26 }
        if password.contains(where: \.isUppercase) { pool += 26 }
        if password.contains(where: \.isNumber) { pool += 10 }
        if password.contains(where: { !$0.isLetter && !$0.isNumber }) { pool += 32 }
        let bits = Double(password.count) * log2(Double(max(pool, 2)))
        switch bits {
        case ..<40: return .weak
        case ..<64: return .fair
        case ..<100: return .strong
        default: return .excellent
        }
    }
}
