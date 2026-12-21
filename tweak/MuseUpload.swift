import PhotosUI
import UniformTypeIdentifiers
import UIKit
import GeckoView

@MainActor
final class MuseUploadPromptDelegate: NSObject, PromptDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private weak var pageController: MusePageController?
    private var continuation: CheckedContinuation<PromptResponse?, Never>?
    private weak var presentedController: UIViewController?
    private var activePromptId: String?
    private enum AcceptedKind {
        case image
        case video
        case audio
        case any
    }

    private var allowsMultiple = false
    private var acceptedMimeTypes: [String] = []
    private var acceptedKind: AcceptedKind = .any
    private var captureMode = 0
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
        acceptedMimeTypes = fileRequest.mimeTypes
        acceptedKind = Self.resolveAcceptedKind(fileRequest.mimeTypes)
        captureMode = fileRequest.capture
        stagingDirectory = Self.stagingRoot
            .appendingPathComponent(fileRequest.id, isDirectory: true)
        isCompleting = false

        museLog("upload prompt id=\(fileRequest.id) mode=\(fileRequest.mode) mime=\(fileRequest.mimeTypes.joined(separator: ",")) capture=\(fileRequest.capture)")

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if captureMode != 0 && canUseCamera {
                presentCamera()
            } else {
                presentSourceMenu()
            }
        }
    }

    private static let stagingRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("MuseUpload", isDirectory: true)

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "heic", "heif", "svg", "avif"]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "webm", "mkv", "avi", "3gp"]
    private static let audioExtensions: Set<String> = ["mp3", "wav", "m4a", "ogg", "aac", "flac", "opus", "webm"]

    private static func resolveAcceptedKind(_ rawTypes: [String]) -> AcceptedKind {
        let tokens = rawTypes.flatMap { $0.split(separator: ",") }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return .any }
        if tokens.contains("*/*") { return .any }
        let allImage = tokens.allSatisfy { $0.hasPrefix("image/") || imageExtensions.contains($0.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
        let allVideo = tokens.allSatisfy { $0.hasPrefix("video/") || videoExtensions.contains($0.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
        let allAudio = tokens.allSatisfy { $0.hasPrefix("audio/") || audioExtensions.contains($0.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }
        if allImage { return .image }
        if allVideo { return .video }
        if allAudio { return .audio }
        return .any
    }

    private var canUseCamera: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && (acceptedKind == .image || acceptedKind == .video || acceptedKind == .any)
    }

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

    private func presentSourceMenu() {
        guard let host = pageController else {
            finish(nil)
            return
        }
        let alert = UIAlertController(title: "添加文件", message: nil, preferredStyle: .actionSheet)
        if acceptedKind == .image || acceptedKind == .video || acceptedKind == .any {
            alert.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self] _ in
                self?.dismissMenuThen { $0.presentPhotos() }
            })
            if canUseCamera {
                alert.addAction(UIAlertAction(title: "相机", style: .default) { [weak self] _ in
                    self?.dismissMenuThen { $0.presentCamera() }
                })
            }
        }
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
        switch acceptedKind {
        case .image: return .images
        case .video: return .videos
        case .audio, .any: return .any(of: [.images, .videos])
        }
    }

    private func presentCamera() {
        guard let host = pageController, canUseCamera else {
            presentSourceMenu()
            return
        }
        let picker = UIImagePickerController()
        picker.delegate = self
        picker.sourceType = .camera
        let available = Set(UIImagePickerController.availableMediaTypes(for: .camera) ?? [])
        let desired: [String]
        switch acceptedKind {
        case .image: desired = [UTType.image.identifier]
        case .video: desired = [UTType.movie.identifier]
        case .audio: desired = []
        case .any: desired = [UTType.image.identifier, UTType.movie.identifier]
        }
        picker.mediaTypes = desired.filter { available.contains($0) }
        guard !picker.mediaTypes.isEmpty else {
            presentSourceMenu()
            return
        }
        if captureMode == 2 && UIImagePickerController.isCameraDeviceAvailable(.front) {
            picker.cameraDevice = .front
        } else if captureMode == 3 && UIImagePickerController.isCameraDeviceAvailable(.rear) {
            picker.cameraDevice = .rear
        }
        if picker.mediaTypes == [UTType.movie.identifier] {
            picker.cameraCaptureMode = .video
        }
        picker.modalPresentationStyle = .fullScreen
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        presentedController = picker
    }

    private func presentDocuments() {
        guard let host = pageController else {
            finish(nil)
            return
        }
        let contentTypes: [UTType]
        switch acceptedKind {
        case .image: contentTypes = [.image]
        case .video: contentTypes = [.movie]
        case .audio: contentTypes = [.audio]
        case .any: contentTypes = [.item]
        }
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

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true) { [weak self] in
            self?.presentedController = nil
            self?.finish(nil)
        }
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        isCompleting = true
        let mediaURL = info[.mediaURL] as? URL
        let imageURL = info[.imageURL] as? URL
        let imageData = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92)
        picker.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            self.presentedController = nil
            Task { @MainActor in
                do {
                    let url: URL
                    if let mediaURL {
                        url = try self.stage(documentURL: mediaURL)
                    } else if let imageURL {
                        url = try self.stage(documentURL: imageURL)
                    } else if let imageData {
                        url = try self.stage(data: imageData, fileExtension: "jpg")
                    } else {
                        self.finish(nil)
                        return
                    }
                    self.complete([url.path])
                } catch {
                    museLog("upload camera stage failed \(error.localizedDescription)")
                    self.finish(nil)
                }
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
            switch acceptedKind {
            case .image: return type.conforms(to: .image)
            case .video: return type.conforms(to: .movie) || type.conforms(to: .video)
            case .audio: return type.conforms(to: .audio)
            case .any: return true
            }
        } ?? (acceptedKind == .any ? candidates.first : nil)
        guard let identifier, let directory = stagingDirectory else { return nil }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }
        return await withCheckedContinuation { continuation in
            itemProvider.loadFileRepresentation(forTypeIdentifier: identifier) { source, error in
                guard let source else {
                    if let error { museLog("upload provider failed \(error.localizedDescription)") }
                    continuation.resume(returning: nil)
                    return
                }
                let ext = source.pathExtension.isEmpty ? (UTType(identifier)?.preferredFilenameExtension ?? "bin") : source.pathExtension
                let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                do {
                    try FileManager.default.copyItem(at: source, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    museLog("upload provider copy failed \(error.localizedDescription)")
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

    private func stage(data: Data, fileExtension: String) throws -> URL {
        guard let directory = stagingDirectory else {
            throw NSError(domain: "MuseUpload", code: 2, userInfo: [NSLocalizedDescriptionKey: "missing staging directory"])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
        try data.write(to: destination, options: .atomic)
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
