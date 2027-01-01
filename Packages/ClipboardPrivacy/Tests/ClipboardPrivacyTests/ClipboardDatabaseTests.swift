import ClipboardPrivacy
import CryptoKit
import Foundation
import SQLCipher
import Security
import Testing

@Suite("Encrypted clipboard database")
struct ClipboardDatabaseTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let key = SymmetricKey(size: .bits256)
    private var url: URL { directory.appending(path: "clipboard.sqlite3") }
    private var database: ClipboardDatabase { ClipboardDatabase(url: url) { _ in key } }

    private func fixture() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let db = try database.open(create: true)
        defer { sqlite3_close_v2(db) }
        let sql = """
            PRAGMA journal_mode=WAL;
            CREATE VIRTUAL TABLE items_fts USING fts5(text, tokenize='trigram');
            INSERT INTO items_fts VALUES ('original-clipboard-canary');
            """
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    }

    @Test func encryptedPagesAndLiveWALSupportTrigramSearch() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try fixture()
        let writer = try database.open()
        defer { sqlite3_close_v2(writer) }
        let insert = "INSERT INTO items_fts VALUES ('ocr-canary-after-checkpoint')"
        try #require(sqlite3_exec(writer, insert, nil, nil, nil) == SQLITE_OK)
        for suffix in ["", "-wal", "-shm"] {
            let bytes = try Data(contentsOf: URL(filePath: url.path + suffix))
            #expect(!bytes.isEmpty)
            for marker in ["SQLite format 3", "original-clipboard-canary", "ocr-canary", "items_fts"] {
                #expect(bytes.range(of: Data(marker.utf8)) == nil)
            }
        }
        let reader = try database.open()
        defer { sqlite3_close_v2(reader) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let query = "SELECT count(*) FROM items_fts WHERE items_fts MATCH 'anar'"
        try #require(sqlite3_prepare_v2(reader, query, -1, &stmt, nil) == SQLITE_OK)
        try #require(sqlite3_step(stmt) == SQLITE_ROW)
        #expect(sqlite3_column_int(stmt, 0) == 2)
    }

    @Test func failedOpensLeaveHistoryIntact() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try fixture()
        let before = try Data(contentsOf: url)
        let wrong = ClipboardDatabase(url: url) { _ in SymmetricKey(size: .bits256) }
        #expect(throws: ClipboardDatabase.Failure.unreadable) { try wrong.open(create: true) }
        let missing = ClipboardDatabase(url: url) { mayCreate in
            #expect(!mayCreate)
            throw ClipboardDatabase.Failure.missingKey
        }
        #expect(throws: ClipboardDatabase.Failure.missingKey) { try missing.open(create: true) }
        #expect(try Data(contentsOf: url) == before)
        let reader = try database.open()
        defer { sqlite3_close_v2(reader) }
        #expect(sqlite3_exec(reader, "SELECT * FROM items_fts", nil, nil, nil) == SQLITE_OK)
    }

    @Test func unkeyedSQLiteCannotReadHistory() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try fixture()
        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        try #require(sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        #expect(sqlite3_exec(db, "SELECT * FROM sqlite_master", nil, nil, nil) == SQLITE_NOTADB)
    }

    @Test func refusesPlaintextWithoutReplacingIt() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        let result = sqlite3_exec(db, "CREATE TABLE history(text TEXT)", nil, nil, nil)
        sqlite3_close_v2(db)
        try #require(result == SQLITE_OK)
        let before = try Data(contentsOf: url)
        try #require(before.starts(with: "SQLite format 3".utf8))
        #expect(throws: ClipboardDatabase.Failure.unreadable) { try database.open(create: true) }
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func lockedKeychainAndInvalidKeyDoNotCreateFiles() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let locked = ClipboardDatabase(url: url) { _ in
            throw ClipboardDatabase.Failure.keychain(errSecInteractionNotAllowed)
        }
        let short = ClipboardDatabase(url: url) { _ in SymmetricKey(size: .bits128) }
        #expect(throws: ClipboardDatabase.Failure.keychain(errSecInteractionNotAllowed)) {
            try locked.open(create: true)
        }
        #expect(throws: ClipboardDatabase.Failure.invalidKey) { try short.open(create: true) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func neverGeneratesReplacementKeyForOrphanedSidecars() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try Data([1]).write(to: URL(filePath: url.path + "-wal"))
        let missing = ClipboardDatabase(url: url) { mayCreate in
            #expect(!mayCreate)
            throw ClipboardDatabase.Failure.missingKey
        }
        #expect(throws: ClipboardDatabase.Failure.missingKey) { try missing.open(create: true) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
