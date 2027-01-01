import Foundation
#if ENCRYPTED
    import ClipboardPrivacy
    import CryptoKit
#endif

@main
struct Benchmark {
    enum Failure: Error { case open, seed, search(String, Int, Int) }

    @MainActor
    static func main() throws {
        for count in CommandLine.arguments.dropFirst().compactMap(Int.init) where count >= 1000 {
            try measure(count)
        }
    }

    @MainActor
    static func measure(_ count: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        #if ENCRYPTED
            let key = SymmetricKey(size: .bits256)
            let database = ClipboardDatabase(url: directory.appending(path: "clipboard.sqlite3")) { _ in key }
            let store = ClipboardStore(database: database)
            let label = "SQLCipher"
        #else
            let store = ClipboardStore(directory: directory)
            let label = "SQLite"
        #endif
        guard store.isOpen else { throw Failure.open }
        defer { store.close() }
        let entries = (0..<count).lazy.map { index in
            ClipboardItem(text: "Invoice #\(index) for customer-\(index % 997) in project-\(index % 37).",
                          sourceBundleID: "test.fixture")
        }
        let started = ContinuousClock.now
        #if ENCRYPTED
            let inserted = ClipboardStore.importStoredItems(in: database, entries)
        #else
            let inserted = ClipboardStore.importStoredItems(inDatabaseAt: store.dbURL, entries)
        #endif
        guard inserted == count else { throw Failure.seed }
        let elapsed = started.duration(to: .now)
        store.load()
        print("\(label) \(count) rows, seed \(elapsed)")
        // Alternate broad, selective, unique and missing queries to defeat the one-query memo.
        var timings: [Double] = []
        for iteration in 0..<110 {
            let index = (iteration * 7919) % count
            let queries = ["invoice", "customer-\(index % 997) in", "#\(index) for", "absent-\(index)"]
            for (position, query) in queries.enumerated() {
                let start = DispatchTime.now().uptimeNanoseconds
                let results = store.search(query, filter: .all)
                let ns = DispatchTime.now().uptimeNanoseconds - start
                let expected = [200, min(200, 1 + (count - 1 - index % 997) / 997), 1, 0]
                guard results.count == expected[position] else { throw Failure.search(query, results.count, expected[position]) }
                if iteration >= 10 { timings.append(Double(ns) / 1_000_000) }
            }
        }
        timings.sort()
        print(String(format: "400 warm queries, p50 %.3f ms, p95 %.3f ms", timings[199], timings[379]))
    }
}
