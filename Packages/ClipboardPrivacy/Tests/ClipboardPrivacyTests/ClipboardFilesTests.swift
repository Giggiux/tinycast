import ClipboardPrivacy
import CryptoKit
import Foundation
import Testing

@Suite("Encrypted clipboard files")
struct ClipboardFilesTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let payload = Data("private clipboard content".utf8)
    private let password = "portable-test-password"

    private func images() throws -> ClipboardImages {
        let key = SymmetricKey(size: .bits256)
        return try ClipboardDatabase(url: directory.appending(path: "db")) { _ in key }.images()
    }

    @Test func migrationResumesAndAuthenticatesNameRoleKeyAndBytes() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let folder = directory.appending(path: ".thumbnails")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = directory.appending(path: "shot.png")
        let thumbnail = folder.appending(path: "shot.png-64.png")
        let renamed = directory.appending(path: "renamed.png")
        let cipher = try images()
        try payload.write(to: original)
        try payload.write(to: thumbnail)
        try cipher.migrate(in: directory)
        let bytes = try Data(contentsOf: original)
        #expect(bytes.range(of: payload) == nil)
        #expect(try Data(contentsOf: thumbnail).range(of: payload) == nil)
        try cipher.migrate(in: directory)
        #expect(try Data(contentsOf: original) == bytes)
        #expect(try cipher.read(original) == payload)
        #expect(try cipher.read(thumbnail, thumbnail: true) == payload)
        #expect(throws: (any Error).self) { try cipher.read(thumbnail) }
        #expect(throws: (any Error).self) { try images().read(original) }
        try bytes.write(to: renamed)
        #expect(throws: (any Error).self) { try cipher.read(renamed) }
        try cipher.write(payload, to: original)
        #expect(try Data(contentsOf: original) != bytes)
        var damaged = bytes
        damaged[damaged.count - 1] ^= 1
        try damaged.write(to: original)
        #expect(throws: (any Error).self) { try cipher.read(original) }
    }

    @Test func streamRequiresThePasswordIDOrderAndFinalFrame() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "history.tcenc")
        let id = UUID()
        #expect(throws: (any Error).self) { try ClipboardBackup.Writer(url: url, id: id, passphrase: "") }
        let writer = try ClipboardBackup.Writer(url: url, id: id, passphrase: password)
        try writer.append(payload)
        let first = try Data(contentsOf: url)
        try writer.append(payload)
        let unfinished = try Data(contentsOf: url)
        try writer.finish()
        let bytes = try Data(contentsOf: url)
        #expect(bytes.range(of: payload) == nil)
        let reader = try ClipboardBackup.Reader(url: url, id: id, passphrase: password)
        #expect(try reader.next() == payload)
        #expect(try reader.next() == payload)
        #expect(try reader.next() == nil)
        #expect(throws: (any Error).self) {
            _ = try ClipboardBackup.Reader(url: url, id: id, passphrase: "wrong").next()
        }
        #expect(throws: (any Error).self) {
            _ = try ClipboardBackup.Reader(url: url, id: UUID(), passphrase: password).next()
        }
        let frameSize = unfinished.count - first.count
        let replay = first + first.suffix(frameSize) + bytes.dropFirst(unfinished.count)
        for damaged in [replay, unfinished, Data(bytes.dropLast()), bytes + Data([1])] {
            try damaged.write(to: url)
            #expect(throws: (any Error).self) {
                let input = try ClipboardBackup.Reader(url: url, id: id, passphrase: password)
                while try input.next() != nil {}
            }
        }
    }
}
