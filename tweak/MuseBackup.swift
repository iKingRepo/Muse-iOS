import Foundation
import SQLite3
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct MuseBackupOptions: Codable {
    var includeCookies: Bool = true
    var includeProfile: Bool = true
    var includeQuota: Bool = false
}

struct MuseBackupCookie: Codable {
    var name: String
    var value: String
    var host: String
    var path: String
    var expiry: Int64
    var lastAccessed: Int64
    var creationTime: Int64
    var isSecure: Int64
    var isHttpOnly: Int64
    var inBrowserElement: Int64
    var sameSite: Int64
    var schemeMap: Int64
    var isPartitionedAttributeSet: Int64
    var updateTime: Int64
}

struct MuseBackupEntry: Codable {
    var account: MuseAccount
    var cookies: [MuseBackupCookie]
}

struct MuseBackupDocument: Codable {
    var format: String
    var version: Int
    var createdAt: Date
    var options: MuseBackupOptions
    var accounts: [MuseBackupEntry]
}

enum MuseBackupConflict: String, Codable, Hashable {
    case overwrite
    case skip
}

struct MuseBackupImportResult {
    var added: Int = 0
    var updated: Int = 0
    var skipped: Int = 0
    var cookieRows: Int = 0
}

struct MuseBackupStagedRestore: Codable {
    var document: MuseBackupDocument
    var selectedIDs: [String]
    var conflict: MuseBackupConflict
}

enum MuseBackupError: LocalizedError {
    case noAccounts
    case databaseUnavailable
    case invalidBackup
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .noAccounts: return "没有选择要备份的账号"
        case .databaseUnavailable: return "找不到账号数据或 Cookie 数据库"
        case .invalidBackup: return "备份文件格式不正确"
        case .writeFailed(let message): return message
        }
    }
}

@MainActor
final class MuseBackupManager {
    static let shared = MuseBackupManager()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {}

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, transient)
    }


    // MARK: - Paths

    private func cookiesPath() -> String? {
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

    private var pendingRestoreURL: URL? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let dir = support?.appendingPathComponent("MuseFloating", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pending-restore.json")
    }

    private func contextAttribute(for accountId: String) -> String {
        let context = MuseAccountStore.shared.contextIds(accountId: accountId)
        return "^geckoViewUserContextId=" + context.safe
    }

    // MARK: - Public API

    func cookieCount(for account: MuseAccount) -> Int {
        guard let path = cookiesPath() else { return 0 }
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return 0
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 600)
        let sql = "SELECT COUNT(*) FROM moz_cookies WHERE originAttributes = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        let attr = contextAttribute(for: account.id)
        bindText(stmt, 1, attr)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    func export(accountIDs: Set<String>, options: MuseBackupOptions) throws -> URL {
        let all = MuseAccountStore.shared.accounts
        let selected = all.filter { accountIDs.contains($0.id) }
        guard !selected.isEmpty else { throw MuseBackupError.noAccounts }
        guard let path = cookiesPath() else { throw MuseBackupError.databaseUnavailable }

        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            throw MuseBackupError.databaseUnavailable
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 900)

        var entries: [MuseBackupEntry] = []
        for source in selected {
            var account = source
            if !options.includeCookies {
                account.logged = false
            }
            if !options.includeProfile {
                account.onlineName = nil
                account.avatarDataURL = nil
            }
            if !options.includeQuota {
                account.quotaFreePercent = nil
                account.quotaResetText = nil
                account.quotaExtraText = nil
                account.quotaExtraPercent = nil
            }
            let cookies = options.includeCookies ? readCookies(db: db, accountId: account.id) : []
            entries.append(MuseBackupEntry(account: account, cookies: cookies))
        }

        let now = Date()
        let document = MuseBackupDocument(
            format: "muse-backup",
            version: 1,
            createdAt: now,
            options: options,
            accounts: entries
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(document)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "Muse-备份-\(formatter.string(from: now)).museaccount"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    func exportAsync(accountIDs: Set<String>, options: MuseBackupOptions) async throws -> URL {
        // 给 SwiftUI 先提交“正在导出”这一帧；冷启动首帧更慢，所以比原来多等一点。
        try await Task.sleep(nanoseconds: 160_000_000)

        // 冷启动时 Gecko 可能还没创建 cookies.sqlite，短暂等待，避免首击抢跑失败。
        var waited = 0
        while cookiesPath() == nil && waited < 20 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }

        let started = Date()
        let url = try export(accountIDs: accountIDs, options: options)
        let elapsed = Date().timeIntervalSince(started)
        let minimumDisplay: TimeInterval = 0.45
        if elapsed < minimumDisplay {
            try? await Task.sleep(nanoseconds: UInt64((minimumDisplay - elapsed) * 1_000_000_000))
        }
        return url
    }

    func makeSnapshotDocument() -> MuseBackupDocument? {
        MuseAccountStore.shared.loadIfNeeded()
        let all = MuseAccountStore.shared.accounts
        guard !all.isEmpty else { return nil }

        var db: OpaquePointer?
        if let path = cookiesPath() {
            if sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
               let opened = db {
                sqlite3_busy_timeout(opened, 600)
            } else {
                if let db { sqlite3_close(db) }
                db = nil
            }
        }
        defer { if let db { sqlite3_close(db) } }

        var entries: [MuseBackupEntry] = []
        for account in all {
            let cookies = db.map { readCookies(db: $0, accountId: account.id) } ?? []
            entries.append(MuseBackupEntry(account: account, cookies: cookies))
        }
        return MuseBackupDocument(
            format: "muse-backup",
            version: 1,
            createdAt: Date(),
            options: MuseBackupOptions(includeCookies: true, includeProfile: true, includeQuota: true),
            accounts: entries
        )
    }

    /// 只迁移当前容器不存在的账号，不覆盖已有账号；Cookie 直接写入数据库。
    func importMigration(
        _ document: MuseBackupDocument,
        accountIDs: Set<String>,
        preferredCurrentId: String?
    ) throws -> MuseBackupImportResult {
        let selected = document.accounts.filter { accountIDs.contains($0.account.id) }
        guard !selected.isEmpty else { throw MuseBackupError.noAccounts }

        let store = MuseAccountStore.shared
        var result = MuseBackupImportResult()
        var cookieEntries: [(String, [MuseBackupCookie])] = []

        for entry in selected {
            if store.account(id: entry.account.id) != nil {
                result.skipped += 1
                continue
            }
            var account = entry.account
            if !document.options.includeCookies {
                account.logged = false
            }
            _ = store.upsert(account)
            result.added += 1
            if document.options.includeCookies, !entry.cookies.isEmpty {
                cookieEntries.append((entry.account.id, entry.cookies))
            }
        }

        if !cookieEntries.isEmpty {
            result.cookieRows = cookieEntries.reduce(0) { $0 + $1.1.count }
            stageMigrationCookies(document: document, entries: cookieEntries)
            if MusePatchInspector.supportsRuntimeCookies() {
                for (accountId, rows) in cookieEntries {
                    MuseGeckoCookies.apply(accountId: accountId, cookies: rows)
                }
                scheduleRuntimePendingCleanup(ids: Set(cookieEntries.map { $0.0 }))
            }
        }

        if let preferredCurrentId,
           store.currentId == MuseAccountStore.defaultAccountId,
           store.account(id: preferredCurrentId) != nil {
            store.setCurrent(preferredCurrentId)
        } else if store.account(id: store.currentId) == nil, let first = store.accounts.first {
            store.setCurrent(first.id)
        }

        return result
    }

    private func stageMigrationCookies(
        document: MuseBackupDocument,
        entries: [(String, [MuseBackupCookie])]
    ) {
        let ids = Set(entries.map { $0.0 })
        let selected = document.accounts.filter { ids.contains($0.account.id) }
        guard !selected.isEmpty else { return }
        let partial = MuseBackupDocument(
            format: document.format,
            version: document.version,
            createdAt: document.createdAt,
            options: document.options,
            accounts: selected
        )
        let staged = MuseBackupStagedRestore(document: partial, selectedIDs: Array(ids), conflict: .overwrite)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(staged), let pending = pendingRestoreURL else { return }
        try? data.write(to: pending, options: .atomic)
        MuseMigrationStore.shared.setPendingRestore(true)
        museLog("migration cookies staged for next boot accounts=\(selected.count)")
    }

    private func scheduleRuntimePendingCleanup(ids: Set<String>) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.clearPendingIfMatches(ids: ids)
        }
    }

    private func clearPendingIfMatches(ids: Set<String>) {
        guard let pending = pendingRestoreURL,
              let data = try? Data(contentsOf: pending) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let staged = try? decoder.decode(MuseBackupStagedRestore.self, from: data),
              Set(staged.selectedIDs) == ids else { return }
        try? FileManager.default.removeItem(at: pending)
        MuseMigrationStore.shared.setPendingRestore(false)
        museLog("runtime cookie restore pending cleared ids=\(ids.count)")
        MuseMigrationStore.shared.captureIfNeeded()
    }

    func readBackup(from url: URL) throws -> MuseBackupDocument {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let document = try? decoder.decode(MuseBackupDocument.self, from: data),
              document.format == "muse-backup",
              document.version >= 1 else {
            throw MuseBackupError.invalidBackup
        }
        return document
    }

    @MainActor
    func importBackup(
        _ document: MuseBackupDocument,
        selectedIDs: Set<String>,
        conflict: MuseBackupConflict
    ) throws -> MuseBackupImportResult {
        let selected = document.accounts.filter { selectedIDs.contains($0.account.id) }
        guard !selected.isEmpty else { throw MuseBackupError.noAccounts }

        var result = MuseBackupImportResult()
        for entry in selected {
            let exists = MuseAccountStore.shared.accounts.contains { $0.id == entry.account.id }
            if exists && conflict == .skip {
                result.skipped += 1
            } else if exists {
                result.updated += 1
            } else {
                result.added += 1
            }
            if document.options.includeCookies {
                result.cookieRows += entry.cookies.count
            }
        }

        let staged = MuseBackupStagedRestore(
            document: document,
            selectedIDs: Array(selectedIDs),
            conflict: conflict
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(staged)
        guard let pending = pendingRestoreURL else {
            throw MuseBackupError.writeFailed("无法创建待恢复目录")
        }
        try data.write(to: pending, options: .atomic)
        MuseMigrationStore.shared.setPendingRestore(true)

        // 账号元数据立即可见；支持的 Gecko 版本会同时走运行时写入立即生效。
        for entry in selected {
            let exists = MuseAccountStore.shared.accounts.contains { $0.id == entry.account.id }
            if exists && conflict == .skip { continue }
            var account = entry.account
            if !document.options.includeCookies {
                account.logged = false
            }
            _ = MuseAccountStore.shared.upsert(account)
        }

        if MusePatchInspector.supportsRuntimeCookies(), document.options.includeCookies {
            let entries = selected.filter { !$0.cookies.isEmpty }
            for entry in entries {
                MuseGeckoCookies.apply(accountId: entry.account.id, cookies: entry.cookies)
            }
            scheduleRuntimePendingCleanup(ids: selectedIDs)
        }
        museLog("backup staged accounts=\(selected.count) cookies=\(result.cookieRows)")
        return result
    }

    /// Called at app startup before any GeckoSession is opened.
    func applyPendingRestoreIfNeeded() {
        guard let pending = pendingRestoreURL,
              FileManager.default.fileExists(atPath: pending.path) else {
            return
        }
        do {
            let data = try Data(contentsOf: pending)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let staged = try decoder.decode(MuseBackupStagedRestore.self, from: data)
            let selected = staged.document.accounts.filter {
                staged.selectedIDs.contains($0.account.id)
            }
            guard !selected.isEmpty else {
                try? FileManager.default.removeItem(at: pending)
                return
            }
            guard let path = cookiesPath() else {
                throw MuseBackupError.databaseUnavailable
            }

            var cookieEntries: [(String, [MuseBackupCookie])] = []
            var result = MuseBackupImportResult()
            for entry in selected {
                let exists = MuseAccountStore.shared.accounts.contains { $0.id == entry.account.id }
                if exists && staged.conflict == .skip {
                    result.skipped += 1
                    continue
                }
                var account = entry.account
                if !staged.document.options.includeCookies {
                    account.logged = false
                }
                let isNew = MuseAccountStore.shared.upsert(account)
                if isNew { result.added += 1 } else { result.updated += 1 }
                if staged.document.options.includeCookies, !entry.cookies.isEmpty {
                    cookieEntries.append((entry.account.id, entry.cookies))
                }
            }
            if !cookieEntries.isEmpty {
                result.cookieRows = try replaceCookies(path: path, entries: cookieEntries)
            }
            try FileManager.default.removeItem(at: pending)
            MuseMigrationStore.shared.setPendingRestore(false)
            museLog("pending restore applied added=\(result.added) updated=\(result.updated) skipped=\(result.skipped) cookies=\(result.cookieRows)")
            MuseMigrationStore.shared.captureIfNeeded()
        } catch {
            museLog("pending restore failed \(error.localizedDescription)")
        }
    }
}

// Called from the dylib constructor before GeckoRuntime.main. This must be
// synchronous: writing cookies.sqlite after Gecko has opened its cookie
// service leaves the in-memory jar empty and the next navigation logs out.
@_cdecl("muse_apply_pending_restore_boot")
public func museApplyPendingRestoreBoot() {
    if Thread.isMainThread {
        MainActor.assumeIsolated {
            MuseBackupManager.shared.applyPendingRestoreIfNeeded()
        }
    } else {
        DispatchQueue.main.sync {
            MainActor.assumeIsolated {
                MuseBackupManager.shared.applyPendingRestoreIfNeeded()
            }
        }
    }
}

private extension MuseBackupManager {
    // MARK: - Cookies

    private func readCookies(db: OpaquePointer, accountId: String) -> [MuseBackupCookie] {
        let sql = """
        SELECT name, value, host, path, expiry, lastAccessed, creationTime,
               isSecure, isHttpOnly, inBrowserElement, sameSite, schemeMap,
               isPartitionedAttributeSet, updateTime
        FROM moz_cookies WHERE originAttributes = ?
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, contextAttribute(for: accountId))
        var rows: [MuseBackupCookie] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            func text(_ index: Int32) -> String {
                guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
                return String(cString: ptr)
            }
            rows.append(MuseBackupCookie(
                name: text(0), value: text(1), host: text(2), path: text(3),
                expiry: sqlite3_column_int64(stmt, 4),
                lastAccessed: sqlite3_column_int64(stmt, 5),
                creationTime: sqlite3_column_int64(stmt, 6),
                isSecure: sqlite3_column_int64(stmt, 7),
                isHttpOnly: sqlite3_column_int64(stmt, 8),
                inBrowserElement: sqlite3_column_int64(stmt, 9),
                sameSite: sqlite3_column_int64(stmt, 10),
                schemeMap: sqlite3_column_int64(stmt, 11),
                isPartitionedAttributeSet: sqlite3_column_int64(stmt, 12),
                updateTime: sqlite3_column_int64(stmt, 13)
            ))
        }
        return rows
    }

    private func replaceCookies(path: String, entries: [(String, [MuseBackupCookie])]) throws -> Int {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            throw MuseBackupError.databaseUnavailable
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1200)
        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION", nil, nil, nil) == SQLITE_OK else {
            throw MuseBackupError.writeFailed("无法开始写入 Cookie 数据库")
        }

        do {
            let deleteSQL = "DELETE FROM moz_cookies WHERE originAttributes = ?"
            var deleteStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, deleteSQL, -1, &deleteStmt, nil) == SQLITE_OK,
                  let deleteStmt else {
                throw MuseBackupError.writeFailed("无法准备 Cookie 清理语句")
            }
            defer { sqlite3_finalize(deleteStmt) }

            let insertSQL = """
            INSERT INTO moz_cookies
            (originAttributes, name, value, host, path, expiry, lastAccessed, creationTime,
             isSecure, isHttpOnly, inBrowserElement, sameSite, schemeMap,
             isPartitionedAttributeSet, updateTime)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """
            var insertStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK,
                  let insertStmt else {
                throw MuseBackupError.writeFailed("无法准备 Cookie 写入语句")
            }
            defer { sqlite3_finalize(insertStmt) }

            var total = 0
            for (accountId, rows) in entries {
                let attr = contextAttribute(for: accountId)
                sqlite3_reset(deleteStmt)
                sqlite3_clear_bindings(deleteStmt)
                bindText(deleteStmt, 1, attr)
                guard sqlite3_step(deleteStmt) == SQLITE_DONE else {
                    throw MuseBackupError.writeFailed("清理旧 Cookie 失败")
                }

                for row in rows {
                    sqlite3_reset(insertStmt)
                    sqlite3_clear_bindings(insertStmt)
                    bindText(insertStmt, 1, attr)
                    bindText(insertStmt, 2, row.name)
                    bindText(insertStmt, 3, row.value)
                    bindText(insertStmt, 4, row.host)
                    bindText(insertStmt, 5, row.path)
                    sqlite3_bind_int64(insertStmt, 6, row.expiry)
                    sqlite3_bind_int64(insertStmt, 7, row.lastAccessed)
                    sqlite3_bind_int64(insertStmt, 8, row.creationTime)
                    sqlite3_bind_int64(insertStmt, 9, row.isSecure)
                    sqlite3_bind_int64(insertStmt, 10, row.isHttpOnly)
                    sqlite3_bind_int64(insertStmt, 11, row.inBrowserElement)
                    sqlite3_bind_int64(insertStmt, 12, row.sameSite)
                    sqlite3_bind_int64(insertStmt, 13, row.schemeMap)
                    sqlite3_bind_int64(insertStmt, 14, row.isPartitionedAttributeSet)
                    sqlite3_bind_int64(insertStmt, 15, row.updateTime)
                    guard sqlite3_step(insertStmt) == SQLITE_DONE else {
                        throw MuseBackupError.writeFailed("写入 Cookie 失败")
                    }
                    total += 1
                }
            }
            guard sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else {
                throw MuseBackupError.writeFailed("提交 Cookie 失败")
            }
            return total
        } catch {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }
}


// MARK: - SwiftUI

struct MuseBackupAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct MuseShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct MusePendingBackup: Identifiable {
    let id = UUID()
    let document: MuseBackupDocument
}

@MainActor
struct MuseBackupView: View {
    let onClose: () -> Void

    @State private var accounts: [MuseAccount]
    @State private var selected: Set<String>
    @State private var cookieCounts: [String: Int]
    @State private var includeCookies = true
    @State private var includeProfile = true
    @State private var includeQuota = false
    @State private var showImporter = false
    @State private var pendingBackup: MusePendingBackup?
    @State private var shareItem: MuseShareItem?
    @State private var alert: MuseBackupAlert?
    @State private var isExporting = false

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        let list = MuseAccountStore.shared.accounts
        var counts: [String: Int] = [:]
        for account in list {
            counts[account.id] = MuseBackupManager.shared.cookieCount(for: account)
        }
        _accounts = State(initialValue: list)
        _selected = State(initialValue: Set(list.map { $0.id }))
        _cookieCounts = State(initialValue: counts)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        hero
                        selectionBar
                        accountList
                        optionsSection
                        notice
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 18)
                }
                bottomBar
            }
            .background(Color(MuseTheme.sidebarBackground).ignoresSafeArea())
            .navigationTitle("备份与恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    MuseCircleIconButton(symbol: "xmark", label: "关闭") {
                        onClose()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer {
                    if access { url.stopAccessingSecurityScopedResource() }
                }
                do {
                    let document = try MuseBackupManager.shared.readBackup(from: url)
                    pendingBackup = MusePendingBackup(document: document)
                } catch {
                    alert = MuseBackupAlert(title: "无法读取备份", message: error.localizedDescription)
                }
            case .failure(let error):
                alert = MuseBackupAlert(title: "导入失败", message: error.localizedDescription)
            }
        }
        .sheet(item: $pendingBackup) { pending in
            MuseBackupImportView(
                document: pending.document,
                onCancel: { pendingBackup = nil },
                onImported: { _ in
                    pendingBackup = nil
                    reloadAccounts()
                    MuseWeb.shared.onAccountChanged?()
                }
            )
        }
        .sheet(item: $shareItem) { item in
            MuseActivityView(items: [item.url])
        }
        .alert(item: $alert) { value in
            Alert(title: Text(value.title), message: Text(value.message), dismissButton: .default(Text("好")))
        }
    }

    private var hero: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color(MuseTheme.blue))
                    .frame(width: 42, height: 42)
                Image(systemName: "arrow.down.doc.fill")
                    .foregroundColor(.white)
                    .font(.system(size: 18, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("备份你的 Muse 账号")
                    .font(.system(size: 15, weight: .bold))
                Text("选择要导出的账号，恢复时无需重新登录。")
                    .font(.system(size: 11))
                    .foregroundColor(Color(MuseTheme.textMuted))
                Text("当前已选 \(selected.count) 个账号")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(MuseTheme.blueText))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(MuseTheme.cardActive))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(MuseTheme.bluePill), lineWidth: 1)
        )
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text("已选 \(selected.count) / \(accounts.count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(MuseTheme.textMuted))
            Spacer()
            Button("全选") {
                MuseHaptics.tap()
                selected = Set(accounts.map { $0.id })
            }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(MusePressButtonStyle())
            Button("取消全选") {
                MuseHaptics.tap()
                selected.removeAll()
            }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(MusePressButtonStyle())
        }
    }

    private var accountList: some View {
        VStack(spacing: 8) {
            ForEach(accounts, id: \.id) { account in
                accountRow(account)
            }
        }
    }

    private func accountRow(_ account: MuseAccount) -> some View {
        let on = selected.contains(account.id)
        return Button {
            MuseHaptics.tap()
            if on { selected.remove(account.id) } else { selected.insert(account.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(on ? Color(MuseTheme.blue) : Color(MuseTheme.iconSearch))
                avatarView(account)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(account.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(MuseTheme.textPrimary))
                            .lineLimit(1)
                        if account.onlineName != nil {
                            Text("已登录")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Color(MuseTheme.greenText))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(MuseTheme.greenPill)))
                        }
                        if account.id == MuseAccountStore.shared.currentId {
                            Text("当前")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Color(MuseTheme.blueText))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(MuseTheme.bluePill)))
                        }
                    }
                    Text("\(cookieCounts[account.id] ?? 0) 个 Cookie")
                        .font(.system(size: 10))
                        .foregroundColor(Color(MuseTheme.textDim))
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color(on ? MuseTheme.cardActive : MuseTheme.cardBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color(on ? MuseTheme.cardActiveBorder : MuseTheme.cardBorder), lineWidth: on ? 1.5 : 1)
            )
        }
        .buttonStyle(MusePressRowStyle())
    }

    @ViewBuilder
    private func avatarView(_ account: MuseAccount) -> some View {
        if let image = MuseAvatarCache.image(for: account) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            Text(String(account.displayName.prefix(1)).uppercased())
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(MuseTheme.blue))
                )
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("备份内容")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Color(MuseTheme.textDim))
                .padding(.leading, 3)
            VStack(spacing: 0) {
                optionRow(
                    title: "登录状态",
                    subtitle: "恢复后直接进入账号，无需重新登录",
                    icon: "key.fill",
                    value: $includeCookies
                )
                Divider().background(Color(MuseTheme.line))
                optionRow(
                    title: "在线昵称与头像",
                    subtitle: "包含网页同步的昵称和头像",
                    icon: "person.crop.circle",
                    value: $includeProfile
                )
                Divider().background(Color(MuseTheme.line))
                optionRow(
                    title: "额度缓存",
                    subtitle: "可选，恢复后立即显示上次额度",
                    icon: "chart.bar.fill",
                    value: $includeQuota
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(MuseTheme.cardBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color(MuseTheme.cardBorder), lineWidth: 1)
            )
            Text("账号名称、头像字符、标签始终会导出；只有「登录状态」会写入 Cookie。")
                .font(.system(size: 10))
                .foregroundColor(Color(MuseTheme.textDim))
                .padding(.leading, 3)
                .padding(.top, 1)
        }
    }

    private func optionRow(
        title: String,
        subtitle: String,
        icon: String,
        value: Binding<Bool>
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(MuseTheme.blue))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(MuseTheme.bluePill)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(Color(MuseTheme.textDim))
            }
            Spacer(minLength: 4)
            Toggle("", isOn: value)
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle())
                .onChange(of: value.wrappedValue) { _ in
                    MuseHaptics.tap()
                }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var notice: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Color(MuseTheme.orangeText))
                .font(.system(size: 11))
            Text("备份文件包含登录 Cookie，请只保存在可信位置。")
                .font(.system(size: 10.5))
                .foregroundColor(Color(MuseTheme.orangeText))
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(MuseTheme.orangePill))
        )
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider().background(Color(MuseTheme.line))
            HStack(spacing: 9) {
                Button {
                    MuseHaptics.tap()
                    showImporter = true
                } label: {
                    Label("导入", systemImage: "square.and.arrow.down")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(Color(MuseTheme.cardBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(Color(MuseTheme.cardBorder), lineWidth: 1)
                        )
                }
                .buttonStyle(MusePressButtonStyle())
                .foregroundColor(Color(MuseTheme.textPrimary))
                .disabled(isExporting)
                .opacity(isExporting ? 0.45 : 1)

                Button {
                    exportSelected()
                } label: {
                    HStack(spacing: 7) {
                        if isExporting {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                        Text(isExporting ? "正在导出…" : "导出 \(selected.count) 个账号")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color(MuseTheme.blue))
                    )
                    .foregroundColor(.white)
                }
                .buttonStyle(MusePressButtonStyle())
                .disabled(selected.isEmpty || isExporting)
                .opacity(selected.isEmpty || isExporting ? 0.45 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Color(MuseTheme.sidebarBackground))
    }

    private func exportSelected() {
        guard !isExporting else { return }
        MuseHaptics.tap()
        isExporting = true
        let ids = selected
        let options = MuseBackupOptions(
            includeCookies: includeCookies,
            includeProfile: includeProfile,
            includeQuota: includeQuota
        )
        Task {
            // 强制让当前 UI 先提交一帧，再进入导出。
            await Task.yield()
            try? await Task.sleep(nanoseconds: 80_000_000)
            museLog("backup export start accounts=\(ids.count)")
            do {
                let url = try await MuseBackupManager.shared.exportAsync(
                    accountIDs: ids,
                    options: options
                )
                await MainActor.run {
                    isExporting = false
                    shareItem = MuseShareItem(url: url)
                    MuseHaptics.success()
                    museLog("backup export done")
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    MuseHaptics.error()
                    alert = MuseBackupAlert(title: "导出失败", message: error.localizedDescription)
                    museLog("backup export failed \(error.localizedDescription)")
                }
            }
        }
    }

    private func reloadAccounts() {
        let list = MuseAccountStore.shared.accounts
        accounts = list
        selected = Set(list.map { $0.id })
        var counts: [String: Int] = [:]
        for account in list {
            counts[account.id] = MuseBackupManager.shared.cookieCount(for: account)
        }
        cookieCounts = counts
    }

    private func importedSummary(_ result: MuseBackupImportResult) -> String {
        "已导入 \(result.added + result.updated) 个账号、\(result.cookieRows) 条 Cookie；账号列表和侧栏已刷新，Cookie 将在下次启动时写入。"
    }
}

@MainActor
struct MuseBackupImportView: View {
    let document: MuseBackupDocument
    let onCancel: () -> Void
    let onImported: (MuseBackupImportResult) -> Void

    @State private var selected: Set<String>
    @State private var conflict: MuseBackupConflict = .overwrite
    @State private var alert: MuseBackupAlert?
    @State private var importedResult: MuseBackupImportResult?
    @State private var importedIDs: Set<String> = []
    @State private var successMessage: String?

    init(
        document: MuseBackupDocument,
        onCancel: @escaping () -> Void,
        onImported: @escaping (MuseBackupImportResult) -> Void
    ) {
        self.document = document
        self.onCancel = onCancel
        self.onImported = onImported
        _selected = State(initialValue: Set(document.accounts.map { $0.account.id }))
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if let successMessage {
                    successBanner(successMessage)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        fileInfo
                        selectionBar
                        rows
                        conflictSection
                        warning
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 18)
                }
                bottomBar
            }
            .background(Color(MuseTheme.sidebarBackground).ignoresSafeArea())
            .navigationTitle("导入备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    MuseCircleIconButton(
                        symbol: "xmark",
                        label: importedResult == nil ? "取消" : "关闭"
                    ) {
                        if let result = importedResult {
                            onImported(result)
                        } else {
                            onCancel()
                        }
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .alert(item: $alert) { value in
            Alert(title: Text(value.title), message: Text(value.message), dismissButton: .default(Text("好")))
        }
    }

    private var fileInfo: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Color(MuseTheme.blue))
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color(MuseTheme.bluePill)))
            VStack(alignment: .leading, spacing: 3) {
                Text("Muse 备份 · \(document.accounts.count) 个账号")
                    .font(.system(size: 13, weight: .semibold))
                Text("\(formatDate(document.createdAt)) · 由 Muse 创建")
                    .font(.system(size: 10))
                    .foregroundColor(Color(MuseTheme.textDim))
            }
            Spacer()
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 15).fill(Color(MuseTheme.cardBackground)))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color(MuseTheme.cardBorder), lineWidth: 1))
    }

    private var selectionBar: some View {
        HStack {
            Text("选择要恢复的账号")
                .font(.system(size: 12, weight: .semibold))
            Text("\(selected.count) / \(document.accounts.count)")
                .font(.system(size: 10))
                .foregroundColor(Color(MuseTheme.textDim))
            Spacer()
            Button("全选") {
                MuseHaptics.tap()
                selected = Set(document.accounts.map { $0.account.id })
            }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(MusePressButtonStyle())
            Button("取消全选") {
                MuseHaptics.tap()
                selected.removeAll()
            }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(MusePressButtonStyle())
        }
    }

    private var rows: some View {
        VStack(spacing: 7) {
            ForEach(document.accounts, id: \.account.id) { entry in
                let on = selected.contains(entry.account.id)
                let already = MuseAccountStore.shared.accounts.contains { $0.id == entry.account.id }
                let imported = importedResult != nil && importedIDs.contains(entry.account.id)
                Button {
                    MuseHaptics.tap()
                    if on { selected.remove(entry.account.id) } else { selected.insert(entry.account.id) }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: on ? "checkmark.square.fill" : "square")
                            .foregroundColor(on ? Color(MuseTheme.blue) : Color(MuseTheme.iconSearch))
                        Text(String(entry.account.displayName.prefix(1)).uppercased())
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color(MuseTheme.blue)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.account.displayName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(Color(MuseTheme.textPrimary))
                            Text("\(entry.cookies.count) 个 Cookie")
                                .font(.system(size: 10))
                                .foregroundColor(Color(MuseTheme.textDim))
                        }
                        Spacer(minLength: 0)
                        Text(imported ? "已导入" : (already ? "已有账号" : "新账号"))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(imported || already ? Color(MuseTheme.greenText) : Color(MuseTheme.textMuted))
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color(on ? MuseTheme.cardActive : MuseTheme.cardBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(on ? MuseTheme.cardActiveBorder : MuseTheme.cardBorder), lineWidth: 1))
                }
                .buttonStyle(MusePressRowStyle())
            }
        }
    }

    private var conflictSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("同 ID 账号冲突时")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(MuseTheme.textMuted))
            Button {
                MuseHaptics.tap()
                conflict = .overwrite
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: conflict == .overwrite ? "largecircle.fill.circle" : "circle")
                        .foregroundColor(conflict == .overwrite ? Color(MuseTheme.blue) : Color(MuseTheme.iconSearch))
                    Text("覆盖本机同 ID 账号")
                        .font(.system(size: 12))
                        .foregroundColor(Color(MuseTheme.textPrimary))
                    Spacer()
                }
            }
            .buttonStyle(MusePressRowStyle())
            Button {
                MuseHaptics.tap()
                conflict = .skip
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: conflict == .skip ? "largecircle.fill.circle" : "circle")
                        .foregroundColor(conflict == .skip ? Color(MuseTheme.blue) : Color(MuseTheme.iconSearch))
                    Text("跳过已存在账号")
                        .font(.system(size: 12))
                        .foregroundColor(Color(MuseTheme.textPrimary))
                    Spacer()
                }
            }
            .buttonStyle(MusePressRowStyle())
        }
        .padding(.top, 2)
    }

    private var warning: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(Color(MuseTheme.orangeText))
            Text("导入会覆盖所选账号的 Cookie 和账号设置，建议先导出当前状态。")
                .font(.system(size: 10.5))
                .foregroundColor(Color(MuseTheme.orangeText))
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(MuseTheme.orangePill)))
    }

    private func successBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Color(MuseTheme.greenText))
            VStack(alignment: .leading, spacing: 3) {
                Text("导入成功")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(MuseTheme.greenText))
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundColor(Color(MuseTheme.greenText))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 13).fill(Color(MuseTheme.greenPill)))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(MuseTheme.greenText).opacity(0.25), lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider().background(Color(MuseTheme.line))
            HStack(spacing: 9) {
                Button(importedResult == nil ? "取消" : "关闭") {
                    MuseHaptics.tap()
                    onCancel()
                }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(MuseTheme.textPrimary))
                    .frame(maxWidth: .infinity)
                    .frame(height: 45)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color(MuseTheme.cardBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color(MuseTheme.cardBorder), lineWidth: 1))
                    .buttonStyle(MusePressButtonStyle())
                Button {
                    MuseHaptics.tap()
                    if let result = importedResult {
                        onImported(result)
                    } else {
                        performImport()
                    }
                } label: {
                    Text(importedResult == nil ? "导入 \(selected.count) 个账号" : "完成")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 45)
                        .background(RoundedRectangle(cornerRadius: 13).fill(importedResult == nil ? Color(MuseTheme.textPrimary) : Color(MuseTheme.greenText)))
                }
                .buttonStyle(MusePressButtonStyle())
                .disabled(importedResult == nil && selected.isEmpty)
                .opacity(importedResult == nil && selected.isEmpty ? 0.45 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 9)
            .padding(.bottom, 9)
        }
        .background(Color(MuseTheme.sidebarBackground))
    }

    @MainActor
    private func performImport() {
        if let result = importedResult {
            onImported(result)
            return
        }
        do {
            let existingIDs = Set(MuseAccountStore.shared.accounts.map(\.id))
            let result = try MuseBackupManager.shared.importBackup(
                document,
                selectedIDs: selected,
                conflict: conflict
            )
            importedResult = result
            importedIDs = Set(selected.filter { conflict != .skip || !existingIDs.contains($0) })
            MuseWeb.shared.onAccountChanged?()
            MuseWeb.shared.refreshLoginStates()
            if MusePatchInspector.supportsRuntimeCookies() {
                successMessage = "已导入 \(result.added + result.updated) 个账号，登录状态正在立即刷新。"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    MuseWeb.shared.reload()
                    MuseWeb.shared.refreshLoginStates()
                }
            } else {
                successMessage = "已导入 \(result.added + result.updated) 个账号，账号列表和侧栏已刷新；Cookie 将于下次启动时写入。"
            }
            let feedback = UINotificationFeedbackGenerator()
            feedback.prepare()
            feedback.notificationOccurred(.success)
        } catch {
            let feedback = UINotificationFeedbackGenerator()
            feedback.prepare()
            feedback.notificationOccurred(.error)
            alert = MuseBackupAlert(title: "导入失败", message: error.localizedDescription)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

struct MuseActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

@MainActor
final class MuseBackupViewController: UIHostingController<MuseBackupView> {
    init(onClose: @escaping () -> Void) {
        super.init(rootView: MuseBackupView(onClose: onClose))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
