import UIKit

enum MuseAccountStatus {
    case notOpened
    case pendingRestore
    case loading
    case failed
    case loggedIn
    case loggedOut
    case expired
    case hibernated
}

struct MuseAccount: Codable {
    var id: String
    var name: String
    var avatar: String = "m"
    var tags: [String] = []
    var lastURL: String?
    var logged: Bool = false
    var hibernated: Bool?
    var onlineName: String?
    var avatarDataURL: String?
    var quotaFreePercent: Int?
    var quotaResetText: String?
    var quotaExtraText: String?
    var quotaExtraPercent: Int?

    var displayName: String {
        if let online = onlineName?.trimmingCharacters(in: .whitespacesAndNewlines), !online.isEmpty {
            return online
        }
        return name
    }

    var displayAvatar: String {
        let trimmed = avatar.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "m" : trimmed
    }
}

@MainActor
final class MuseAccountStore {
    static let shared = MuseAccountStore()
    static let defaultAccountId = "default"
    static let legacyRawContextId = "muse1"
    static let legacySafeContextId = "gvctx6d75736531"

    private(set) var accounts: [MuseAccount] = []
    private(set) var currentId: String = MuseAccountStore.defaultAccountId
    private var loaded = false

    private struct Snapshot: Codable {
        var accounts: [MuseAccount]
        var currentId: String
    }

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MuseFloating", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("accounts.json")
    }

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
           !snapshot.accounts.isEmpty {
            accounts = snapshot.accounts
            if accounts.contains(where: { $0.id == snapshot.currentId }) {
                currentId = snapshot.currentId
            } else {
                currentId = accounts[0].id
            }
            return
        }
        var first = MuseAccount(id: Self.defaultAccountId, name: "默认账号")
        first.avatar = "m"
        first.lastURL = MuseConfig.lastURL
        accounts = [first]
        currentId = first.id
        save()
    }

    func save() {
        let snapshot = Snapshot(accounts: accounts, currentId: currentId)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    var current: MuseAccount {
        loadIfNeeded()
        return accounts.first(where: { $0.id == currentId }) ?? accounts[0]
    }

    func account(id: String) -> MuseAccount? {
        loadIfNeeded()
        return accounts.first(where: { $0.id == id })
    }

    @discardableResult
    func addAccount() -> MuseAccount {
        loadIfNeeded()
        var account = MuseAccount(id: UUID().uuidString, name: "账号 \(accounts.count + 1)")
        account.avatar = "m"
        accounts.append(account)
        save()
        return account
    }

    func setCurrent(_ id: String) {
        loadIfNeeded()
        guard accounts.contains(where: { $0.id == id }) else { return }
        currentId = id
        save()
    }

    func update(_ id: String, _ body: (inout MuseAccount) -> Void) {
        loadIfNeeded()
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        body(&accounts[index])
        save()
    }

    /// Restores an account without changing its UUID. Returns true when it was new.
    @discardableResult
    func upsert(_ account: MuseAccount) -> Bool {
        loadIfNeeded()
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
            save()
            return false
        }
        accounts.append(account)
        save()
        return true
    }

    func remove(_ id: String) {
        loadIfNeeded()
        guard accounts.count > 1, let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts.remove(at: index)
        if currentId == id {
            currentId = accounts[min(index, accounts.count - 1)].id
        }
        save()
    }

    func move(_ id: String, direction: Int) {
        loadIfNeeded()
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        var target = index + direction
        if direction == -100 { target = 0 }
        if direction == 100 { target = accounts.count - 1 }
        target = max(0, min(accounts.count - 1, target))
        guard target != index else { return }
        let account = accounts.remove(at: index)
        accounts.insert(account, at: target)
        save()
    }

    func contextIds(for account: MuseAccount) -> (safe: String, raw: String) {
        if account.id == Self.defaultAccountId {
            return (Self.legacySafeContextId, Self.legacyRawContextId)
        }
        let raw = "muse-\(account.id)"
        let hex = raw.utf8.map { String(format: "%02x", $0) }.joined()
        return ("gvctx" + hex, raw)
    }

    func contextIds(accountId: String) -> (safe: String, raw: String) {
        if accountId == Self.defaultAccountId {
            return (Self.legacySafeContextId, Self.legacyRawContextId)
        }
        let raw = "muse-\(accountId)"
        let hex = raw.utf8.map { String(format: "%02x", $0) }.joined()
        return ("gvctx" + hex, raw)
    }
}

enum MuseTheme {
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor {
        UIColor(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1)
    }

    static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { trait in
            trait.userInterfaceStyle == .dark ? dark : light
        }
    }

    static let railBackground = dynamic(light: rgb(0xEF, 0xF1, 0xF5), dark: rgb(0x0F, 0x11, 0x14))
    static let textPrimary = dynamic(light: rgb(0x17, 0x19, 0x1E), dark: rgb(0xE9, 0xEB, 0xEE))
    static let textMuted = dynamic(light: rgb(0x6F, 0x78, 0x87), dark: rgb(0x96, 0x9D, 0xA8))
    static let textDim = dynamic(light: rgb(0x9B, 0xA2, 0xAE), dark: rgb(0x74, 0x7A, 0x85))
    static let iconPrimary = dynamic(light: rgb(0x4A, 0x51, 0x5C), dark: rgb(0xAE, 0xB4, 0xBD))
    static let iconSearch = dynamic(light: rgb(0x8A, 0x91, 0x9E), dark: rgb(0x6F, 0x76, 0x80))
    static let blue = dynamic(light: rgb(0x2F, 0x7C, 0xF6), dark: rgb(0x3D, 0x7F, 0xFF))
    static let green = dynamic(light: rgb(0x28, 0xB4, 0x4D), dark: rgb(0x34, 0xC7, 0x59))
    static let red = dynamic(light: rgb(0xE0, 0x3B, 0x3B), dark: rgb(0xFF, 0x5A, 0x5A))
    static let orange = dynamic(light: rgb(0xE8, 0x8A, 0x1A), dark: rgb(0xF5, 0xA6, 0x2E))
    static let purple = dynamic(light: rgb(0x8A, 0x5C, 0xD6), dark: rgb(0xA9, 0x83, 0xF0))
    static let line = dynamic(light: rgb(0xDC, 0xE1, 0xE8), dark: rgb(0x23, 0x26, 0x2D))
    static let dotOff = dynamic(light: rgb(0xB8, 0xBF, 0xC9), dark: rgb(0x4A, 0x4F, 0x57))
    static let rowActive = dynamic(light: rgb(0xE3, 0xEE, 0xFF), dark: rgb(0x1B, 0x27, 0x40))
    static let inputBackground = dynamic(light: UIColor.white, dark: rgb(0x0F, 0x11, 0x14))
    static let addBackground = dynamic(light: rgb(0xFB, 0xFC, 0xFE), dark: rgb(0x16, 0x18, 0x1D))
    static let addStroke = dynamic(light: rgb(0xC5, 0xD0, 0xDF), dark: rgb(0x2E, 0x39, 0x47))
    static let sidebarBackground = dynamic(light: rgb(0xF3, 0xF4, 0xF9), dark: rgb(0x0F, 0x11, 0x15))
    static let cardBackground = dynamic(light: UIColor.white, dark: rgb(0x1B, 0x1E, 0x25))
    static let cardActive = dynamic(light: rgb(0xED, 0xF4, 0xFF), dark: rgb(0x17, 0x26, 0x42))
    static let cardBorder = dynamic(light: rgb(0xE8, 0xEB, 0xF3), dark: rgb(0x24, 0x28, 0x31))
    static let cardActiveBorder = dynamic(light: rgb(0x9C, 0xC0, 0xFF), dark: rgb(0x37, 0x60, 0xA6))
    static let barTrack = dynamic(light: rgb(0xE5, 0xE9, 0xF0), dark: rgb(0x30, 0x35, 0x40))
    static let sidebarFill = dynamic(light: rgb(0xE9, 0xEC, 0xF4), dark: rgb(0x1B, 0x1E, 0x25))

    static func rgba(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat) -> UIColor {
        UIColor(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: a)
    }

    static let greenPill = dynamic(light: rgba(40, 180, 77, 0.15), dark: rgba(52, 199, 89, 0.18))
    static let bluePill = dynamic(light: rgba(47, 124, 246, 0.14), dark: rgba(88, 150, 255, 0.18))
    static let grayPill = dynamic(light: rgba(120, 128, 142, 0.13), dark: rgba(140, 148, 162, 0.16))
    static let orangePill = dynamic(light: rgba(232, 138, 26, 0.16), dark: rgba(245, 166, 48, 0.18))
    static let purplePill = dynamic(light: rgba(138, 92, 214, 0.16), dark: rgba(166, 129, 236, 0.18))
    static let redPill = dynamic(light: rgba(224, 59, 59, 0.14), dark: rgba(255, 92, 92, 0.18))
    static let greenText = dynamic(light: rgb(0x1F, 0x9E, 0x46), dark: rgb(0x52, 0xC7, 0x69))
    static let blueText = dynamic(light: rgb(0x2F, 0x7C, 0xF6), dark: rgb(0x6B, 0xA8, 0xFF))
    static let orangeText = dynamic(light: rgb(0xD1, 0x79, 0x0E), dark: rgb(0xF5, 0xA6, 0x30))
    static let purpleText = dynamic(light: rgb(0x7C, 0x4F, 0xD0), dark: rgb(0xB0, 0x8A, 0xEC))
    static let redText = dynamic(light: rgb(0xD6, 0x36, 0x36), dark: rgb(0xFF, 0x6E, 0x6E))
    static let grayText = dynamic(light: rgb(0x6B, 0x72, 0x80), dark: rgb(0x9A, 0xA2, 0xB2))
}
