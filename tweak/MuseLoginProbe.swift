import Foundation
import SQLite3

enum MuseLoginState {
    case unknown
    case loggedIn
    case loggedOut
    case expired
}

/// Reads Gecko's cookies.sqlite (read-only) to tell whether an account's
/// container still holds a Muse session cookie. The database is tiny and
/// lives inside the app container, so this stays off the main thread.
final class MuseLoginProbe {
    static let shared = MuseLoginProbe()

    private let queue = DispatchQueue(label: "com.ikingrepo.muse.loginprobe", qos: .utility)
    func probe(contexts: [String: String], completion: @escaping ([String: MuseLoginState]) -> Void) {
        queue.async {
            let states = Self.readStates(contexts: contexts)
            DispatchQueue.main.async { completion(states) }
        }
    }

    private static func cookiesDatabasePath() -> String? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let base = support?.appendingPathComponent(".mozilla/firefox") else { return nil }
        guard let dirs = try? FileManager.default.contentsOfDirectory(
            at: base,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        for dir in dirs {
            let candidate = dir.appendingPathComponent("cookies.sqlite").path
            if FileManager.default.fileExists(atPath: candidate) { return candidate }
        }
        return nil
    }

    private static func contextKey(_ originAttributes: String?) -> String {
        guard let originAttributes,
              let range = originAttributes.range(of: "geckoViewUserContextId=") else {
            return "default"
        }
        let rest = originAttributes[range.upperBound...]
        let value = rest.prefix { $0 != "&" && $0 != "^" }
        return value.isEmpty ? "default" : String(value)
    }

    private static func readStates(contexts: [String: String]) -> [String: MuseLoginState] {
        guard let path = cookiesDatabasePath() else { return [:] }

        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            museLog("login probe open failed")
            return [:]
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 800)

        let sql = "SELECT name, expiry, originAttributes FROM moz_cookies WHERE host LIKE '%muse.ai'"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            museLog("login probe prepare failed")
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var sessionExpiry: [String: Int64] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(stmt, 0) else { continue }
            let name = String(cString: namePtr)
            guard name == "hatch_sess" else { continue }
            let expiry = sqlite3_column_int64(stmt, 1)
            let oaPtr = sqlite3_column_text(stmt, 2)
            let key = contextKey(oaPtr.map { String(cString: $0) })
            let previous = sessionExpiry[key] ?? 0
            if expiry > previous { sessionExpiry[key] = expiry }
        }

        let now = Int64(Date().timeIntervalSince1970)
        var result: [String: MuseLoginState] = [:]
        for (accountId, safe) in contexts {
            let key = accountId == "default" ? "default" : safe
            guard let expiry = sessionExpiry[key] else {
                result[accountId] = .loggedOut
                continue
            }
            if expiry <= 0 {
                result[accountId] = .loggedIn
                continue
            }
            let seconds = expiry > 10_000_000_000 ? expiry / 1000 : expiry
            result[accountId] = seconds < now ? .expired : .loggedIn
        }
        return result
    }
}
