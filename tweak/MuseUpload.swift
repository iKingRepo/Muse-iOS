import UIKit
import GeckoView

@MainActor
final class MuseUploadPromptDelegate: NSObject, PromptDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private weak var pageController: MusePageController?
    private var continuation: CheckedContinuation<PromptResponse?, Never>?
    private weak var presentedController: UIViewController?
    private var activePromptId: String?
    private var allowsMultiple = false
    private var stagingDirectory: URL?
    private var isCompleting = false

    override init() {
        super.init()
        cleanupStaleStagingDirectories()
    }

    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        guard case .file(let fileRequest) = request else { return nil }
        guard session === MuseWeb.shared.activeSession,
              let pageController = MuseWeb.shared.pageController else {
            museLog("upload prompt ignored inactive session id=\(fileRequest.id)")
            return nil
        }
        guard continuation == nil else {
            museLog("upload prompt ignored busy id=\(fileRequest.id)")
            return nil
        }

        self.pageController = pageController
        activePromptId = fileRequest.id
        allowsMultiple = fileRequest.mode == "multiple"
        stagingDirectory = Self.stagingRoot
            .appendingPathComponent(fileRequest.id, isDirectory: true)
        isCompleting = false

        museLog("upload prompt id=\(fileRequest.id) mode=\(fileRequest.mode)")

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            DispatchQueue.main.async { [weak self] in
                self?.presentDocuments()
            }
        }
    }

    private static let stagingRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("MuseUpload", isDirectory: true)

    private func cleanupStaleStagingDirectories() {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: Self.stagingRoot, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return }
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        for url in entries {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff { try? fm.removeItem(at: url) }
        }
    }

    func onPromptDismiss(session: GeckoSession, promptId: String) {
        guard promptId == activePromptId else { return }
        cancelAndFinish()
    }

    private func presentDocuments() {
        guard let window = pageController?.viewIfLoaded?.window,
              let presenter = topViewController(in: window),
              presenter.viewIfLoaded?.window === window,
              !presenter.isBeingPresented,
              !presenter.isBeingDismissed else {
            museLog("upload picker presenter unavailable")
            finish(nil)
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        picker.delegate = self
        presenter.present(picker, animated: true)
        picker.presentationController?.delegate = self
        presentedController = picker
        museLog("upload picker presented host=\(type(of: presenter))")
    }

    private func topViewController(in window: UIWindow) -> UIViewController? {
        var current = window.rootViewController
        while let presented = current?.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        if let navigation = current as? UINavigationController {
            current = navigation.visibleViewController
        }
        if let tab = current as? UITabBarController {
            current = tab.selectedViewController
        }
        while let presented = current?.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        isCompleting = true
        controller.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            self.presentedController = nil
            do {
                let selected = self.allowsMultiple ? urls : Array(urls.prefix(1))
                let staged = try selected.map { try self.stage(documentURL: $0) }
                self.complete(staged.map(\.path))
            } catch {
                museLog("upload document stage failed \(error.localizedDescription)")
                self.finish(nil)
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        controller.dismiss(animated: true) { [weak self] in
            self?.presentedController = nil
            self?.finish(nil)
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard !isCompleting else { return }
        finish(nil)
    }

    private func stage(documentURL: URL) throws -> URL {
        guard let directory = stagingDirectory else {
            throw NSError(domain: "MuseUpload", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing staging directory"])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let didAccess = documentURL.startAccessingSecurityScopedResource()
        defer { if didAccess { documentURL.stopAccessingSecurityScopedResource() } }
        let ext = documentURL.pathExtension
        let destination = directory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext.isEmpty ? "bin" : ext)
        try FileManager.default.copyItem(at: documentURL, to: destination)
        return destination
    }

    private func complete(_ paths: [String]) {
        guard !paths.isEmpty else {
            finish(nil)
            return
        }
        let bytes = paths.compactMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? NSNumber }.reduce(0) { $0 + $1.int64Value }
        museLog("upload selected count=\(paths.count) bytes=\(bytes)")
        finish(.files(["files": paths]))
    }

    private func cancelAndFinish() {
        presentedController?.dismiss(animated: false)
        presentedController = nil
        finish(nil)
    }

    private func finish(_ response: PromptResponse?) {
        guard let continuation else { return }
        let directory = stagingDirectory
        if response == nil, let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        self.continuation = nil
        activePromptId = nil
        stagingDirectory = nil
        isCompleting = false
        continuation.resume(returning: response)
    }
}
