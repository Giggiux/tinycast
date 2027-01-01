import CryptoKit
import Foundation
import SQLCipher
import Security

/// All connections, including background readers, must key the handle before touching the schema.
public struct ClipboardDatabase: Sendable {
    public enum Failure: Error, Equatable {
        case keychain(OSStatus)
        case missingKey
        case invalidKey
        case open
        case cipherUnavailable
        case unreadable
    }

    public let url: URL
    private let loadKey: @Sendable (Bool) throws -> SymmetricKey

    public init(url: URL, bundleID: String) {
        self.init(url: url) { create in
            try Self.keychainKey(service: bundleID + ".clipboard", create: create)
        }
    }

    public init(url: URL, loadKey: @escaping @Sendable (_ mayCreate: Bool) throws -> SymmetricKey) {
        self.url = url
        self.loadKey = loadKey
    }

    public func images() throws -> ClipboardImages {
        try ClipboardImages(root: loadKey(false))
    }

    /// The caller owns the returned handle and must close it with SQLCipher's sqlite3_close_v2.
    public func open(create: Bool = false) throws -> OpaquePointer {
        let mayCreate = create && ["", "-wal", "-shm", "-journal"].allSatisfy {
            !FileManager.default.fileExists(atPath: url.path + $0)
        }
        let key = try loadKey(mayCreate)
        guard key.bitCount == 256 else { throw Failure.invalidKey }
        let flags = SQLITE_OPEN_READWRITE | (mayCreate ? SQLITE_OPEN_CREATE : 0)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let db = handle else {
            sqlite3_close_v2(handle)
            throw Failure.open
        }
        do {
            try Self.configure(db, key: key)
            return db
        } catch {
            sqlite3_close_v2(db)
            throw error
        }
    }

    private static func configure(_ db: OpaquePointer, key: SymmetricKey) throws {
        // SQLCipher raw-key notation avoids a password KDF on every OCR search connection.
        let hex = Array("0123456789abcdef".utf8)
        var raw = Data("x'".utf8)
        raw.reserveCapacity(67)
        defer { raw.resetBytes(in: raw.indices) }
        key.withUnsafeBytes { bytes in
            for byte in bytes {
                raw.append(hex[Int(byte >> 4)])
                raw.append(hex[Int(byte & 15)])
            }
        }
        raw.append(UInt8(ascii: "'"))
        let result = raw.withUnsafeBytes { sqlite3_key(db, $0.baseAddress, Int32($0.count)) }
        guard result == SQLITE_OK else { throw Failure.cipherUnavailable }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "PRAGMA cipher_version", -1, &statement, nil) == SQLITE_OK,
            sqlite3_step(statement) == SQLITE_ROW, sqlite3_column_bytes(statement, 0) > 0
        else { throw Failure.cipherUnavailable }
        sqlite3_busy_timeout(db, 5000)
        let verify = "PRAGMA temp_store=MEMORY; SELECT count(*) FROM sqlite_master;"
        guard sqlite3_exec(db, verify, nil, nil, nil) == SQLITE_OK else { throw Failure.unreadable }
    }

    // Use the login Keychain, which also works with Tinycast's self-signed local builds.
    private static func keychainKey(service: String, create: Bool) throws -> SymmetricKey {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "database-v1"
        ]
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess {
            guard let data = result as? Data, data.count == 32 else { throw Failure.invalidKey }
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { throw Failure.keychain(status) }
        guard create else { throw Failure.missingKey }
        let key = SymmetricKey(size: .bits256)
        var addition = item
        addition[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let added = SecItemAdd(addition as CFDictionary, nil)
        // Another process may have initialized the same store. Never replace its key.
        if added == errSecDuplicateItem { return try keychainKey(service: service, create: false) }
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        return key
    }
}
