import Foundation
import SQLite3

public struct SavedCard: Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var isTemplate: Bool
    public var updated: Date
}

public struct PrintRecord: Identifiable, Equatable {
    public var id = UUID()
    public var jobID: Int
    public var printer: String
    public var title: String
    public var detail: String
    public var date: Date
    public var state: Int
    public var back: Bool
    public init(jobID: Int, printer: String, title: String, detail: String, date: Date = Date(), state: Int = 3, back: Bool = false) {
        self.back = back
        self.jobID = jobID; self.printer = printer; self.title = title; self.detail = detail; self.date = date; self.state = state
    }
}

public struct StoreError: LocalizedError {
    public var errorDescription: String?
    public init(errorDescription: String) { self.errorDescription = errorDescription }
}

/// Stockage local SQLite (cartes, modèles, brouillon, historique d'impression).
public final class Store {
    private var db: OpaquePointer?

    /// Dossier d'origine conservé après le changement de nom, pour garder les cartes existantes.
    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NFC Card Studio/studio.sqlite")
    }

    public init(url: URL = Store.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw fail() }
        sqlite3_busy_timeout(db, 3000)
        try run("CREATE TABLE IF NOT EXISTS docs(id TEXT PRIMARY KEY, name TEXT NOT NULL, template INTEGER NOT NULL, updated REAL NOT NULL, json BLOB NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS jobs(id TEXT PRIMARY KEY, job INTEGER, printer TEXT, title TEXT, detail TEXT, date REAL, state INTEGER)")
        // Base créée avant la version 1.4 : ajoute la colonne « verso ».
        if try !run("PRAGMA table_info(jobs)", row: { Self.text($0, 1) }).contains("back") {
            try run("ALTER TABLE jobs ADD COLUMN back INTEGER NOT NULL DEFAULT 0")
        }
        try run("CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value BLOB)")
    }
    deinit { sqlite3_close(db) }

    private func fail() -> StoreError { StoreError(errorDescription: "Base de données : " + String(cString: sqlite3_errmsg(db))) }

    @discardableResult
    private func run<T>(_ sql: String, _ args: [Any] = [], row: (OpaquePointer) -> T?) throws -> [T] {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { throw fail() }
        defer { sqlite3_finalize(st) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a {
            case let s as String: sqlite3_bind_text(st, n, s, -1, transient)
            case let d as Data: _ = d.withUnsafeBytes { sqlite3_bind_blob64(st, n, $0.baseAddress, UInt64(d.count), transient) }
            case let v as Double: sqlite3_bind_double(st, n, v)
            case let v as Int: sqlite3_bind_int64(st, n, Int64(v))
            default: fatalError("type SQL non géré")
            }
        }
        var out: [T] = []
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: if let r = row(st) { out.append(r) }
            case SQLITE_DONE: return out
            default: throw fail()
            }
        }
    }
    private func run(_ sql: String, _ args: [Any] = []) throws { _ = try run(sql, args) { _ in 0 } }
    private static func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    private static func blob(_ s: OpaquePointer, _ i: Int32) -> Data {
        sqlite3_column_blob(s, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, i))) } ?? Data()
    }

    public func save(_ d: CardDocument, template: Bool) throws {
        try run("INSERT OR REPLACE INTO docs VALUES(?,?,?,?,?)", [d.id.uuidString, d.name, template ? 1 : 0, Date().timeIntervalSince1970, try JSONEncoder().encode(d)])
    }
    public func load(_ id: UUID) throws -> CardDocument? {
        try run("SELECT json FROM docs WHERE id=?", [id.uuidString]) { Self.blob($0, 0) }.first.map { try JSONDecoder().decode(CardDocument.self, from: $0) }
    }
    public func delete(_ id: UUID) throws { try run("DELETE FROM docs WHERE id=?", [id.uuidString]) }
    public func list() throws -> [SavedCard] {
        try run("SELECT id,name,template,updated FROM docs ORDER BY updated DESC") {
            SavedCard(id: UUID(uuidString: Self.text($0, 0)) ?? UUID(), name: Self.text($0, 1), isTemplate: sqlite3_column_int($0, 2) == 1, updated: Date(timeIntervalSince1970: sqlite3_column_double($0, 3)))
        }
    }

    public func saveDraft(_ d: CardDocument) throws { try run("INSERT OR REPLACE INTO kv VALUES('draft',?)", [try JSONEncoder().encode(d)]) }
    public func draft() throws -> CardDocument? {
        try run("SELECT value FROM kv WHERE key='draft'") { Self.blob($0, 0) }.first.map { try JSONDecoder().decode(CardDocument.self, from: $0) }
    }

    public func save(_ s: Supplies) throws { try run("INSERT OR REPLACE INTO kv VALUES('supplies',?)", [try JSONEncoder().encode(s)]) }
    public func supplies() throws -> Supplies? {
        try run("SELECT value FROM kv WHERE key='supplies'") { Self.blob($0, 0) }.first.map { try JSONDecoder().decode(Supplies.self, from: $0) }
    }

    public func save(_ r: PrintRecord) throws {
        try run("INSERT OR REPLACE INTO jobs(id,job,printer,title,detail,date,state,back) VALUES(?,?,?,?,?,?,?,?)", [r.id.uuidString, r.jobID, r.printer, r.title, r.detail, r.date.timeIntervalSince1970, r.state, r.back ? 1 : 0])
    }
    public func records() throws -> [PrintRecord] {
        try run("SELECT id,job,printer,title,detail,date,state,back FROM jobs ORDER BY date DESC LIMIT 200") {
            var r = PrintRecord(jobID: Int(sqlite3_column_int64($0, 1)), printer: Self.text($0, 2), title: Self.text($0, 3), detail: Self.text($0, 4), date: Date(timeIntervalSince1970: sqlite3_column_double($0, 5)), state: Int(sqlite3_column_int($0, 6)), back: sqlite3_column_int($0, 7) == 1)
            r.id = UUID(uuidString: Self.text($0, 0)) ?? UUID()
            return r
        }
    }
}
