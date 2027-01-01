import Foundation
import Security

enum BackupPasswordError: LocalizedError {
    case tooShort
    case unlock
    case save

    var errorDescription: String? {
        switch self {
        case .tooShort: String(localized: "Use at least 12 characters.")
        case .unlock: String(localized: "Incorrect passphrase, or the file is corrupted.")
        case .save: String(localized: "Backup exported, but the passphrase couldn’t be saved to iCloud Keychain.")
        }
    }
}

/// Each export gets its own entry. The local clipboard database key never enters this keychain.
enum BackupKeychain {
    /// Only provisioned builds with an explicit app Keychain group can sync backup passwords.
    static let isEntitled: Bool = {
        guard let task = SecTaskCreateFromSelf(nil),
            let groups = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) as? [String],
            let appID = SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil) as? String
        else { return false }
        return groups.contains(appID)
    }()

    private static func query(_ id: UUID) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: (Bundle.main.bundleIdentifier ?? "com.giggiux.tinycast") + ".clipboard-backup",
            kSecAttrAccount: id.uuidString,
            kSecUseDataProtectionKeychain: true,
            kSecAttrSynchronizable: true
        ]
    }

    static func save(_ password: String, for id: UUID) throws {
        guard isEntitled else { throw BackupPasswordError.save }
        var attributes = query(id)
        attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        attributes[kSecValueData] = Data(password.utf8)
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw BackupPasswordError.save
        }
    }

    static func read(_ id: UUID) -> String? {
        guard isEntitled else { return nil }
        var attributes = query(id)
        attributes[kSecReturnData] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &item) == errSecSuccess,
            let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
