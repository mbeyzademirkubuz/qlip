import Foundation
import SQLite3

// Sistem SQLite kutuphanesi uzerinde ince bir sarmalayici (dis bagimlilik yok).
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLValue {
    case int(Int64)
    case double(Double)
    case text(String)
    case blob(Data)
    case null
}

struct SQLiteError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

final class SQLiteDB {
    private var handle: OpaquePointer?

    init(path: String) throws {
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            throw SQLiteError(message: "Veritabani acilamadi: \(path)")
        }
        try exec("PRAGMA journal_mode=WAL;")
        try exec("PRAGMA synchronous=NORMAL;")
    }

    deinit { sqlite3_close(handle) }

    var lastErrorMessage: String { String(cString: sqlite3_errmsg(handle)) }
    var lastInsertID: Int64 { sqlite3_last_insert_rowid(handle) }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "bilinmeyen hata"
            sqlite3_free(err)
            throw SQLiteError(message: msg)
        }
    }

    func prepare(_ sql: String, _ params: [SQLValue] = []) throws -> SQLStatement {
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) != SQLITE_OK {
            throw SQLiteError(message: lastErrorMessage)
        }
        let s = SQLStatement(stmt!)
        s.bind(params)
        return s
    }

    func run(_ sql: String, _ params: [SQLValue] = []) throws {
        let s = try prepare(sql, params)
        if s.stepRaw() != SQLITE_DONE {
            throw SQLiteError(message: lastErrorMessage)
        }
    }

    var userVersion: Int {
        get { (try? prepare("PRAGMA user_version").firstInt()) ?? 0 }
        set { try? exec("PRAGMA user_version = \(newValue)") }
    }
}

final class SQLStatement {
    private let stmt: OpaquePointer
    init(_ stmt: OpaquePointer) { self.stmt = stmt }
    deinit { sqlite3_finalize(stmt) }

    func bind(_ params: [SQLValue]) {
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .int(let v): sqlite3_bind_int64(stmt, idx, v)
            case .double(let v): sqlite3_bind_double(stmt, idx, v)
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            case .blob(let d):
                d.withUnsafeBytes { raw in
                    _ = sqlite3_bind_blob(stmt, idx, raw.baseAddress, Int32(d.count), SQLITE_TRANSIENT)
                }
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
    }

    func stepRaw() -> Int32 { sqlite3_step(stmt) }
    func next() -> Bool { sqlite3_step(stmt) == SQLITE_ROW }

    func int(_ i: Int32) -> Int64 { sqlite3_column_int64(stmt, i) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
    func text(_ i: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, i) else { return nil }
        return String(cString: c)
    }
    func blob(_ i: Int32) -> Data? {
        guard !isNull(i), let p = sqlite3_column_blob(stmt, i) else { return nil }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
    }

    func firstInt() -> Int? { next() ? Int(int(0)) : nil }
}
