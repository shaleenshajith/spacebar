import Foundation
import SQLite3

/// Site icons for browser tabs, read from the browser's own icon database in its
/// profile folders, so nothing is fetched from the internet. Chromium browsers
/// only: Safari keeps its icons where other apps can't read them.
///
/// Reads files, so call it off the main thread. What's found is kept.
enum Favicons {
    /// Each browser's folder in ~/Library/Application Support.
    private static let folders: [String: String] = [
        "com.google.Chrome": "Google/Chrome",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "org.chromium.Chromium": "Chromium",
    ]

    private static let lock = NSLock()
    /// PNG data by page URL; nil data means the browser has no icon for it.
    nonisolated(unsafe) private static var cache: [String: Data?] = [:]

    /// The best icon (closest to 32 pixels, for 16 points on a Retina screen)
    /// for each page URL the browser has one for.
    static func icons(for urls: [String], bundleID: String) -> [String: Data] {
        guard let folder = folders[bundleID] else { return [:] }
        var result: [String: Data] = [:]
        var wanted: [String] = []
        lock.lock()
        for url in Set(urls) {
            if let cached = cache[url] {
                if let cached { result[url] = cached }
            } else {
                wanted.append(url)
            }
        }
        lock.unlock()
        guard !wanted.isEmpty else { return result }

        let databases = profileDatabases(in: folder)
        var found: [String: Data?] = [:]
        for url in wanted {
            var data: Data?
            for database in databases {
                data = database.icon(for: url)
                if data != nil { break }
            }
            found[url] = data
            if let data { result[url] = data }
        }
        databases.forEach { $0.close() }

        lock.lock()
        if cache.count > 2000 { cache.removeAll() }
        cache.merge(found) { $1 }
        lock.unlock()
        return result
    }

    /// The Favicons database of every profile (Default, Profile 1, …).
    private static func profileDatabases(in folder: String) -> [IconDatabase] {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(folder)
        let profiles = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return profiles
            .sorted { ($0 == "Default" ? 0 : 1, $0) < ($1 == "Default" ? 0 : 1, $1) }
            .map { root.appendingPathComponent($0).appendingPathComponent("Favicons") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .compactMap(IconDatabase.init)
    }
}

/// One profile's icon database, opened read-only. "immutable" skips SQLite's
/// locks, which the browser holds while it runs; at worst a read comes back stale.
private final class IconDatabase {
    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init?(_ file: URL) {
        guard let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              sqlite3_open_v2("file:\(path)?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else {
            sqlite3_close(db)
            return nil
        }
    }

    func close() {
        sqlite3_close(db)
        db = nil
    }

    /// The page's own icon, or else one from another page on the same site.
    func icon(for pageURL: String) -> Data? {
        let best = "ORDER BY ABS(b.width - 32), b.width DESC LIMIT 1"
        if let data = query("""
            SELECT b.image_data FROM icon_mapping m JOIN favicon_bitmaps b ON b.icon_id = m.icon_id
            WHERE m.page_url = ?1 \(best)
            """, [pageURL]) {
            return data
        }
        // Same scheme and host: every page URL from "https://host/" up to "https://host0".
        guard let url = URL(string: pageURL), let scheme = url.scheme, let host = url.host(), !host.isEmpty else { return nil }
        let site = "\(scheme)://\(host)"
        return query("""
            SELECT b.image_data FROM icon_mapping m JOIN favicon_bitmaps b ON b.icon_id = m.icon_id
            WHERE m.page_url >= ?1 AND m.page_url < ?2 \(best)
            """, [site + "/", site + "0"])
    }

    private func query(_ sql: String, _ values: [String]) -> Data? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), value, -1, Self.transient)
        }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, 0))
        return count > 0 ? Data(bytes: bytes, count: count) : nil
    }
}
