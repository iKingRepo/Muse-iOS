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

    static func cookieHeader(accountId: String, safeContext: String) -> String? {
        guard let path = cookiesDatabasePath() else { return nil }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 800)

        let sql = "SELECT name, value, expiry, originAttributes FROM moz_cookies WHERE host = 'muse.ai' OR host = '.muse.ai' ORDER BY expiry DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }

        let key = accountId == "default" ? "default" : safeContext
        let now = Int64(Date().timeIntervalSince1970)
        var cookies: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(stmt, 0),
                  let valuePtr = sqlite3_column_text(stmt, 1) else { continue }
            let expiry = sqlite3_column_int64(stmt, 2)
            let oaPtr = sqlite3_column_text(stmt, 3)
            guard contextKey(oaPtr.map { String(cString: $0) }) == key else { continue }
            if expiry > 0 {
                let seconds = expiry > 10_000_000_000 ? expiry / 1000 : expiry
                if seconds < now { continue }
            }
            let name = String(cString: namePtr)
            let value = String(cString: valuePtr)
            if cookies[name] == nil { cookies[name] = value }
        }
        guard cookies["hatch_sess"] != nil else { return nil }
        return cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }
}

struct MuseQuotaResult {
    let pct: Int
    let reset: String
    let extra: String
    let extraPct: Int
}

final class MuseQuotaProbe {
    static let shared = MuseQuotaProbe()
    private let queue = DispatchQueue(label: "com.ikingrepo.muse.quotaprobe", qos: .utility)

    private static let actionId = "40c985ea28ddf1a46e03882544f090568fddef8571"
    private static let routerState = "[\"\",{\"children\":[\"(shell)\",{\"children\":[\"settings\",{\"children\":[\"usage\",{\"children\":[\"__PAGE__\",{}]}]}]}]}]"

    func fetch(accountId: String, safeContext: String, completion: @escaping (MuseQuotaResult?) -> Void) {
        queue.async {
            guard let cookie = MuseLoginProbe.cookieHeader(accountId: accountId, safeContext: safeContext) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 15
            let session = URLSession(configuration: config)

            var request = URLRequest(url: URL(string: "https://muse.ai/settings/usage")!)
            request.httpMethod = "POST"
            request.httpShouldHandleCookies = false
            request.timeoutInterval = 12
            request.setValue("text/x-component", forHTTPHeaderField: "Accept")
            request.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.setValue(Self.actionId, forHTTPHeaderField: "Next-Action")
            request.setValue(Self.routerState, forHTTPHeaderField: "Next-Router-State-Tree")
            request.setValue("/settings/usage", forHTTPHeaderField: "Next-Url")
            request.setValue("https://muse.ai", forHTTPHeaderField: "Origin")
            request.setValue("https://muse.ai/settings/usage", forHTTPHeaderField: "Referer")
            request.setValue("empty", forHTTPHeaderField: "Sec-Fetch-Dest")
            request.setValue("cors", forHTTPHeaderField: "Sec-Fetch-Mode")
            request.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
            request.httpBody = "[{\"includeAgreement\":true}]".data(using: .utf8)

            let task = session.dataTask(with: request) { data, response, error in
                defer { session.finishTasksAndInvalidate() }
                guard error == nil, let data,
                      let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                let result = Self.parse(data)
                DispatchQueue.main.async { completion(result) }
            }
            task.resume()
        }
    }

    private static func parse(_ data: Data) -> MuseQuotaResult? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var subscription: [String: Any]?
        for line in text.split(separator: "\n") {
            let s = String(line)
            guard s.hasPrefix("1:") else { continue }
            let json = String(s.dropFirst(2))
            if let raw = try? JSONSerialization.jsonObject(with: Data(json.utf8)),
               let obj = raw as? [String: Any],
               let sub = obj["subscription"] as? [String: Any] {
                subscription = sub
                break
            }
        }
        guard let sub = subscription else { return nil }

        let usage = sub["usage"] as? [String: Any] ?? [:]
        let state = usage["state"] as? String ?? sub["state"] as? String ?? ""
        let usageLabel = sub["usageRowValueLabel"] as? String ?? ""
        var pct = -1
        if state == "UNLIMITED" {
            pct = 0
        } else if let raw = usage["percentUsed"] as? NSNumber {
            let v = raw.doubleValue
            pct = v > 0 && v < 1 ? Int((v * 100).rounded()) : Int(v.rounded())
        }
        if pct < 0, let m = firstGroup("([0-9]+(?:\\.[0-9]+)?)\\s*%", in: usageLabel) {
            pct = Int((Double(m) ?? 0).rounded())
        }
        pct = max(0, min(100, pct))

        let topupLabel = sub["topupRowValueLabel"] as? String ?? ""
        var extra = ""
        if let m = firstGroup("剩余\\s*([0-9.,]+\\s*(?:亿|万|B|M))", in: topupLabel) {
            extra = m.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if extra.isEmpty, let balance = sub["topupBalance"] as? NSNumber, balance.doubleValue > 0 {
            extra = "\(Int((balance.doubleValue / 1_000_000_000).rounded()))B"
        }
        var extraPct = 0
        if let m = firstGroup("已使用\\s*([0-9]+(?:\\.[0-9]+)?)\\s*%", in: topupLabel) {
            extraPct = Int((Double(m) ?? 0).rounded())
        }

        var reset = ""
        if let resetsAt = usage["resetsAt"] as? NSNumber {
            let ts = resetsAt.doubleValue
            let date = Date(timeIntervalSince1970: ts > 1_000_000_000_000 ? ts / 1000 : ts)
            let comps = Calendar.current.dateComponents([.month, .day], from: date)
            if let month = comps.month, let day = comps.day {
                reset = "\(month)月\(day)日重置"
            }
        }
        if reset.isEmpty, let subtitle = sub["statusSubtitle"] as? String,
           let m = firstGroup("([0-9]{1,2}月[0-9]{1,2}日)", in: subtitle) {
            reset = m + "重置"
        }

        guard pct >= 0 || !extra.isEmpty else { return nil }
        return MuseQuotaResult(pct: pct, reset: reset, extra: extra, extraPct: extraPct)
    }

    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
