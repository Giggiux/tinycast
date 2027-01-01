import CryptoKit
import Foundation

/// A separate key and authenticated name keep originals and derivatives from being interchangeable.
public struct ClipboardImages: Sendable {
    private let key: SymmetricKey
    private static let header = Data("TCIMG1".utf8)

    init(root: SymmetricKey) throws {
        guard root.bitCount == 256 else { throw ClipboardDatabase.Failure.invalidKey }
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: root, info: Data("Tinycast clipboard images v1".utf8), outputByteCount: 32)
    }

    private func context(_ url: URL, thumbnail: Bool) -> Data {
        Data(((thumbnail ? "thumbnail/" : "original/") + url.lastPathComponent).utf8)
    }

    public func write(_ data: Data, to url: URL, thumbnail: Bool = false) throws {
        let box = try AES.GCM.seal(data, using: key, authenticating: context(url, thumbnail: thumbnail))
        guard let bytes = box.combined else { throw CocoaError(.fileWriteUnknown) }
        try (Self.header + bytes).write(to: url, options: .atomic)
    }

    public func read(_ url: URL, thumbnail: Bool = false) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.starts(with: Self.header) else { throw CocoaError(.fileReadCorruptFile) }
        let box = try AES.GCM.SealedBox(combined: data.dropFirst(Self.header.count))
        return try AES.GCM.open(box, using: key, authenticating: context(url, thumbnail: thumbnail))
    }

    /// The first fork used plain image files. Atomic replacement makes an interrupted upgrade resumable.
    public func migrate(in directory: URL) throws {
        let files = FileManager.default
        for folder in [directory, directory.appending(path: ".thumbnails")] {
            guard files.fileExists(atPath: folder.path) else { continue }
            let values = try folder.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
            for url in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileResourceTypeKey]) {
                guard (try url.resourceValues(forKeys: [.fileResourceTypeKey])).fileResourceType == .regular,
                    !url.lastPathComponent.hasPrefix(".") else { continue }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                if data.starts(with: Self.header) { continue }
                try write(data, to: url, thumbnail: folder != directory)
            }
        }
    }
}
