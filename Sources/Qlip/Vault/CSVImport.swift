import Foundation

// Chrome / Safari / Firefox / 1Password / Bitwarden sifre disa aktarimlari (CSV).
enum CSVImport {
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { inQuotes = false }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\n", "\r\n":
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                case "\r": break
                default: field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    static func entries(from text: String) -> [VaultEntry] {
        let rows = parse(text)
        guard let header = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }) else { return [] }
        func col(_ names: [String]) -> Int? { header.firstIndex { names.contains($0) } }
        let title = col(["title", "name", "başlık", "baslik"])
        let url = col(["url", "website", "login_uri", "web site", "site"])
        let user = col(["username", "login", "login_username", "user", "email", "kullanıcı adı"])
        let pass = col(["password", "login_password", "şifre", "sifre", "parola"])
        let notes = col(["notes", "note", "extra", "comments", "not"])
        guard let pass else { return [] }
        let now = Date()
        return rows.dropFirst().compactMap { r in
            func v(_ i: Int?) -> String { guard let i, i < r.count else { return "" }; return r[i] }
            let password = v(pass)
            guard !password.isEmpty else { return nil }
            var t = v(title)
            let u = v(url)
            if t.isEmpty { t = URL(string: u)?.host ?? (u.isEmpty ? "İçe aktarılan" : u) }
            return VaultEntry(title: t, username: v(user), password: password, url: u, notes: v(notes),
                              createdAt: now, updatedAt: now)
        }
    }
}
