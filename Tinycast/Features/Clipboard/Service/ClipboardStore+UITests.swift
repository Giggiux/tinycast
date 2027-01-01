#if TINYCAST_UI_TESTS
    import ClipboardPrivacy
    import CryptoKit
    import Foundation

    extension ClipboardStore {
        /// Only the EndToEnd configuration uses a per-run key and synthetic rows from the test host.
        static func uiTestStore() -> ClipboardStore {
            let environment = ProcessInfo.processInfo.environment
            let database = ClipboardDatabase(url: AppPaths.applicationSupport().appending(path: "clipboard.sqlite3")) { _ in
                guard let value = environment["TINYCAST_TEST_KEY"], let bytes = Data(base64Encoded: value) else {
                    throw ClipboardDatabase.Failure.missingKey
                }
                return SymmetricKey(data: bytes)
            }
            let store = ClipboardStore(database: database, opensDatabase: false)
            if ProcessRole.current == .main, let clips = environment["TINYCAST_TEST_CLIPS"] {
                store.open()
                for text in clips.components(separatedBy: .newlines) {
                    store.addText(text, sourceBundleID: nil)
                }
            }
            return store
        }
    }
#endif
