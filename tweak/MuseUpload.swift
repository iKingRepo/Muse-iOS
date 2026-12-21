import PhotosUI
import UniformTypeIdentifiers
import UIKit
import GeckoView

@MainActor
final class MuseUploadPromptDelegate: NSObject, PromptDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private weak var pageController: MusePageController?
    private var continuation: CheckedContinuation<PromptResponse?, Never>?
    private weak var presentedController: UIViewController?
    private var activePromptId: String?
    private var allowsMultiple = false
    private var acceptedMimeTypes: [String] = []
    private var stagingDirectory: URL?
    private var isCompleting = false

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
        acceptedMimeTypes = fileRequest.mimeTypes
        stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuseUpload", isDirectory: true)
            .appendingPathComponent(fileRequest.id, isDirectory: true)
        isCompleting = false

        museLog("upload prompt id=\(fileRequest.id) mode=\(fileRequest.mode) mime=\(fileRequest.mimeTypes.joined(separator: ",")) capture=\(fileRequest.capture)")

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            presentSourceMenu()
        }
    }

    func onPromptDismiss(session: GeckoSession, promptId: String) {
        guard promptId == activePromptId else { return }
        cancelAndFinish()
    }

    private func presentSourceMenu() {
        guard let host = pageController else {
            finish(nil)
            return
        }
        let alert = UIAlertController(title: "添加文件", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self] _ in
            self?.dismissMenuThen { $0.presentPhotos() }
        })
        alert.addAction(UIAlertAction(title: "浏览文件", style: .default) { [weak self] _ in
            self?.dismissMenuThen { $0.presentDocuments() }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.finish(nil)
        })
        if let popover = alert.popoverPresentationController {
            popover.sourceView = host.view
            popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        host.present(alert, animated: true)
        alert.presentationController?.delegate = self
        presentedController = alert
    }

    private func dismissMenuThen(_ action: @escaping @MainActor (MuseUploadPromptDelegate) -> Void) {
        guard let host = pageController else {
            finish(nil)
            return
        }
        host.dismiss(animated: true) { [weak self] in
            guard let self, self.continuation != nil else { return }
            action(self)
        }
    }

    private func presentPhotos() {
        guard let host = pageController else {
            finish(nil)
            return
        }
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = photoFilter()
        configuration.selectionLimit = allowsMultiple ? 0 : 1
        configuration.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        presentedController = picker
    }

    private func photoFilter() -> PHPickerFilter {
        let types = acceptedMimeTypes.map { $0.lowercased() }
        let wantsImage = types.isEmpty || types.contains { $0.hasPrefix("image/") || $0 == "*/*" }
        let wantsVideo = types.isEmpty || types.contains { $0.hasPrefix("video/") || $0 == "*/*" }
        if wantsImage && wantsVideo { return .any(of: [.images, .videos]) }
        if wantsVideo { return .videos }
        return .images
    }

    private func presentDocuments() {
        guard let host = pageController else {
            finish(nil)
            return
        }
        let types = acceptedMimeTypes.compactMap { UTType(mimeType: $0) }
        let contentTypes = types.isEmpty ? [UTType.item] : types
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        picker.delegate = self
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        presentedController = picker
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        isCompleting = true
        picker.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            self.presentedController = nil
            Task { @MainActor in
                let selected = self.allowsMultiple ? results : Array(results.prefix(1))
                var paths: [String] = []
                for result in selected {
                    if let url = await self.stage(itemProvider: result.itemProvider) {
                        paths.append(url.path)
                    }
                }
                self.complete(paths)
            }
        }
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

    private func stage(itemProvider: NSItemProvider) async -> URL? {
        let candidates = itemProvider.registeredTypeIdentifiers
        let identifier = candidates.first { id in
            guard let type = UTType(id) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .video)
        } ?? candidates.first
        guard let identifier, let directory = stagingDirectory else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return await withCheckedContinuation { continuation in
            itemProvider.loadFileRepresentation(forTypeIdentifier: identifier) { source, error in
                guard let source else {
                    if let error { museLog("upload photo load failed \(error.localizedDescription)") }
                    continuation.resume(returning: nil)
                    return
                }
                let ext = source.pathExtension.isEmpty ? "bin" : source.pathExtension
                let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                do {
                    try FileManager.default.copyItem(at: source, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    museLog("upload photo copy failed \(error.localizedDescription)")
                    continuation.resume(returning: nil)
                }
            }
        }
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
        museLog("upload selected count=\(paths.count) bytes=\(paths.compactMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? NSNumber }.reduce(0) { $0 + $1.int64Value })")
        finish(.files(["files": paths]))
    }

    private func cancelAndFinish() {
        presentedController?.dismiss(animated: false)
        presentedController = nil
        finish(nil)
    }

    private func finish(_ response: PromptResponse?) {
        guard let continuation else { return }
        self.continuation = nil
        activePromptId = nil
        isCompleting = false
        continuation.resume(returning: response)
    }
}
