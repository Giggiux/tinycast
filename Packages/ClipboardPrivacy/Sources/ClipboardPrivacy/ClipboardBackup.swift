import CommonCrypto
import CryptoKit
import Foundation

/// One authenticated frame per clipboard entry. The final empty frame commits the entry count.
/// A fresh random salt is stored with each stream. Only encrypted data reaches staging.
public enum ClipboardBackup {
    public enum Failure: Error { case missingPassphrase, damaged }

    // Limit allocations before processing an untrusted frame length.
    private static let maximumRecordBytes = 256 * 1024 * 1024
    private static let header = Data("TCBACKUP1".utf8)

    private static func derive(_ passphrase: String, salt: Data) throws -> SymmetricKey {
        guard !passphrase.isEmpty else { throw Failure.missingPassphrase }
        let password = Array(passphrase.utf8CString)
        var bytes = [UInt8](repeating: 0, count: 32)
        defer { bytes.withUnsafeMutableBytes { _ = $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        let status = salt.withUnsafeBytes { buffer in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), password, password.count - 1,
                buffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32)
        }
        guard status == kCCSuccess else { throw Failure.damaged }
        return SymmetricKey(data: bytes)
    }

    private static func context(_ id: UUID, _ index: Int) -> Data {
        Data("TCBACKUP1/\(id.uuidString)/\(index)".utf8)
    }

    public final class Writer {
        private let file: FileHandle
        private let key: SymmetricKey
        private let id: UUID
        private var index = 0

        public init(url: URL, id: UUID, passphrase: String) throws {
            self.id = id
            let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            key = try derive(passphrase, salt: salt)
            try (header + salt).write(to: url, options: .withoutOverwriting)
            file = try FileHandle(forWritingTo: url)
            try file.seekToEnd()
        }

        public func append(_ data: Data) throws {
            guard !data.isEmpty, data.count <= maximumRecordBytes else { throw Failure.damaged }
            try frame(data)
        }

        private func frame(_ data: Data) throws {
            let box = try AES.GCM.seal(data, using: key, authenticating: context(id, index))
            guard let bytes = box.combined else { throw Failure.damaged }
            try file.write(contentsOf: withUnsafeBytes(of: UInt64(bytes.count).bigEndian) { Data($0) })
            try file.write(contentsOf: bytes)
            index += 1
        }

        public func finish() throws {
            try frame(Data())
            try file.close()
        }
    }

    public final class Reader {
        private let file: FileHandle
        private let key: SymmetricKey
        private let id: UUID
        private let length: UInt64
        private var index = 0

        public init(url: URL, id: UUID, passphrase: String) throws {
            self.id = id
            file = try FileHandle(forReadingFrom: url)
            length = try file.seekToEnd()
            try file.seek(toOffset: 0)
            guard try file.read(upToCount: header.count) == header,
                let salt = try file.read(upToCount: 16), salt.count == 16 else { throw Failure.damaged }
            key = try derive(passphrase, salt: salt)
        }

        public func next() throws -> Data? {
            guard let prefix = try file.read(upToCount: 8), prefix.count == 8 else { throw Failure.damaged }
            let size = prefix.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).bigEndian }
            let position = try file.offset()
            guard size >= 28, size <= maximumRecordBytes + 28, position <= length,
                size <= length - position, let count = Int(exactly: size),
                let data = try file.read(upToCount: count), data.count == count else { throw Failure.damaged }
            let bytes = try AES.GCM.open(
                AES.GCM.SealedBox(combined: data), using: key, authenticating: context(id, index))
            index += 1
            if !bytes.isEmpty { return bytes }
            guard try file.offset() == length else { throw Failure.damaged }
            return nil
        }
    }
}
