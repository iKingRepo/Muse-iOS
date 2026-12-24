import Foundation
import GeckoView

@MainActor
enum MuseGeckoCookies {
    private struct Payload: Codable {
        var contextId: String
        var replace: Bool
        var cookies: [MuseBackupCookie]
    }

    static func apply(accountId: String, cookies: [MuseBackupCookie]) {
        guard !cookies.isEmpty else { return }
        let context = MuseAccountStore.shared.contextIds(accountId: accountId)
        let payload = Payload(contextId: context.safe, replace: true, cookies: cookies)
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8) else { return }
        GeckoRuntime.dispatchEvent(
            type: "GeckoView:MuseSetCookies",
            message: ["payload": json]
        )
        museLog("cookies dispatched account=\(accountId.prefix(8)) count=\(cookies.count) context=\(context.safe)")
    }
}
