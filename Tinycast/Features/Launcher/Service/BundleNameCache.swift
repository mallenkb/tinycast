import Foundation

/// Every name a bundle carries on disk, re-read only when its modification date moves.
struct BundleNameCache: Sendable {
    private struct Entry: Sendable {
        let modified: Date?
        /// Preferred-language names first; `scan` takes the first as the display name.
        let names: [String]
    }

    private var languages: [String] = []
    private var entries: [String: Entry] = [:]

    struct Scan: Sendable {
        private let previous: [String: Entry]
        private(set) var current = BundleNameCache()

        init(reusing cache: BundleNameCache, languages: [String]) {
            previous = cache.languages == languages ? cache.entries : [:]
            current.languages = languages
        }

        mutating func names(for url: URL, base: String, developmentRegion: String?) -> [String] {
            let path = url.path
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            if let cached = previous[path], cached.modified == modified {
                current.entries[path] = cached
                return cached.names
            }
            let names = BundleLocalization.names(
                for: url, base: base, developmentRegion: developmentRegion, languages: current.languages)
            current.entries[path] = Entry(modified: modified, names: names)
            return names
        }
    }
}
