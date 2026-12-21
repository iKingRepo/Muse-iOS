import PhotosUI
import UniformTypeIdentifiers
import UIKit
import GeckoView

@MainActor
private final class MuseUploadSourceMenuController: UIAlertController {
    var onDismissed: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        let handler = onDismissed
        onDismissed = nil
        DispatchQueue.main.async { handler?() }
    }
}

@MainActor
final class MuseUploadPromptDelegate: NSObject, PromptDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private weak var pageController: MusePageController?
    private var continuation: CheckedContinuation<PromptResponse?, Never>?
    private weak var presentedController: UIViewController?
    private var activePromptId: String?
    private enum AcceptedMedia {
        case image
        case video
        case mixed
    }

    private var allowsMultiple = false
    private var acceptedMedia: AcceptedMedia = .mixed
    private var captureMode = 0
    private var followupPicker: (@MainActor (MuseUploadPromptDelegate) -> Void)?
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
        acceptedMedia = Self.resolveAcceptedMedia(fileRequest.mimeTypes)
        captureMode = fileRequest.capture
        stagingDirectory = Self.stagingRoot
            .appendingPathComponent(fileRequest.id, isDirectory: true)
        isCompleting = false

        museLog("upload prompt id=\(fileRequest.id) mode=\(fileRequest.mode) mime=\(fileRequest.mimeTypes.joined(separator: ",")) capture=\(fileRequest.capture)")

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            DispatchQueue.main.async { [weak self] in
                self?.presentSourceMenu()
            }
        }
    }

    private static let stagingRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("MuseUpload", isDirectory: true)

    private static func resolveAcceptedMedia(_ values: [String]) -> AcceptedMedia {
        let types = values.flatMap { $0.split(separator: ",") }
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !types.isEmpty else { return .mixed }
        if types.contains("*/*") { return .mixed }
        let image = types.allSatisfy { $0.hasPrefix("image/") }
        let video = types.allSatisfy { $0.hasPrefix("video/") }
        if image { return .image }
        if video { return .video }
        return .mixed
    }

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && !(UIImagePickerController.availableMediaTypes(for: .camera) ?? []).isEmpty
    }

    private var cameraTitle: String {
        switch acceptedMedia {
        case .image: return "拍照"
        case .video: return "录制视频"
        case .mixed: return "拍照或录视频"
        }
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

    private func presenter() -> UIViewController? {
        guard let window = pageController?.viewIfLoaded?.window,
              let presenter = topViewController(in: window),
              presenter.viewIfLoaded?.window === window,
              !presenter.isBeingPresented,
              !presenter.isBeingDismissed else { return nil }
        return presenter
    }

    private func presentSourceMenu() {
        guard let host = presenter(), let view = pageController?.viewIfLoaded else {
            museLog("upload menu presenter unavailable")
            finish(nil)
            return
        }
        let alert = MuseUploadSourceMenuController(title: nil, message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self] _ in
            self?.queueFollowupPicker { $0.presentPhotos() }
        })
        let camera = UIAlertAction(title: cameraTitle, style: .default) { [weak self] _ in
            self?.queueFollowupPicker { $0.presentCamera() }
        }
        camera.isEnabled = cameraAvailable
        alert.addAction(camera)
        alert.addAction(UIAlertAction(title: "选择文件", style: .default) { [weak self] _ in
            self?.queueFollowupPicker { $0.presentDocuments() }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        alert.onDismissed = { [weak self] in self?.sourceMenuDidDismiss() }
        presentedController = alert
        host.present(alert, animated: true)
        museLog("upload source menu presenting host=\(type(of: host))")
    }

    private func queueFollowupPicker(_ action: @escaping @MainActor (MuseUploadPromptDelegate) -> Void) {
        followupPicker = action
        museLog("upload source selected; waiting for menu dismissal")
    }

    private func sourceMenuDidDismiss() {
        presentedController = nil
        guard continuation != nil else { return }
        if let action = followupPicker {
            followupPicker = nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.continuation != nil else { return }
                museLog("upload source menu dismissed; presenting picker")
                action(self)
            }
        } else {
            museLog("upload source menu dismissed; cancel")
            finish(nil)
        }
    }

    private func presentPhotos() {
        guard let host = presenter() else {
            museLog("upload photos presenter unavailable")
            finish(nil)
            return
        }
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        switch acceptedMedia {
        case .image: configuration.filter = .images
        case .video: configuration.filter = .videos
        case .mixed: configuration.filter = .any(of: [.images, .videos])
        }
        configuration.selectionLimit = allowsMultiple ? 0 : 1
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        presentedController = picker
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        museLog("upload photos picker presented host=\(type(of: host))")
    }

    private func presentCamera() {
        guard cameraAvailable, let host = presenter() else {
            museLog("upload camera unavailable")
            presentSourceMenu()
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        let available = Set(UIImagePickerController.availableMediaTypes(for: .camera) ?? [])
        let wanted: [String]
        switch acceptedMedia {
        case .image: wanted = [UTType.image.identifier]
        case .video: wanted = [UTType.movie.identifier]
        case .mixed: wanted = [UTType.image.identifier, UTType.movie.identifier]
        }
        picker.mediaTypes = wanted.filter { available.contains($0) }
        guard !picker.mediaTypes.isEmpty else {
            museLog("upload camera media types unavailable")
            finish(nil)
            return
        }
        if captureMode == 2 && UIImagePickerController.isCameraDeviceAvailable(.front) {
            picker.cameraDevice = .front
        } else if captureMode == 3 && UIImagePickerController.isCameraDeviceAvailable(.rear) {
            picker.cameraDevice = .rear
        }
        if picker.mediaTypes == [UTType.movie.identifier] { picker.cameraCaptureMode = .video }
        picker.modalPresentationStyle = .fullScreen
        presentedController = picker
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        museLog("upload camera picker presented host=\(type(of: host))")
    }

    private func presentDocuments() {
        guard let host = presenter() else {
            museLog("upload file picker presenter unavailable")
            finish(nil)
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        picker.delegate = self
        presentedController = picker
        host.present(picker, animated: true)
        picker.presentationController?.delegate = self
        museLog("upload file picker presented host=\(type(of: host))")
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
        let imageData = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92)
        picker.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            self.presentedController = nil
            do {
                let staged: URL
                if let mediaURL {
                    staged = try self.stage(documentURL: mediaURL)
                } else if let imageData {
                    staged = try self.stage(data: imageData, fileExtension: "jpg")
                } else {
                    self.finish(nil)
                    return
                }
                self.complete([staged.path])
            } catch {
                museLog("upload camera stage failed \(error.localizedDescription)")
                self.finish(nil)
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
        guard !isCompleting, !(presentationController.presentedViewController is MuseUploadSourceMenuController) else { return }
        finish(nil)
    }

    private func stage(itemProvider: NSItemProvider) async -> URL? {
        let accepted: [UTType]
        switch acceptedMedia {
        case .image: accepted = [.image]
        case .video: accepted = [.movie]
        case .mixed: accepted = [.image, .movie]
        }
        let identifier = itemProvider.registeredTypeIdentifiers.first { id in
            guard let type = UTType(id) else { return false }
            return accepted.contains { type.conforms(to: $0) }
        }
        guard let identifier, let directory = stagingDirectory else { return nil }
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }
        return await withCheckedContinuation { continuation in
            itemProvider.loadFileRepresentation(forTypeIdentifier: identifier) { source, error in
                guard let source else {
                    if let error { museLog("upload photo provider failed \(error.localizedDescription)") }
                    continuation.resume(returning: nil)
                    return
                }
                let ext = source.pathExtension.isEmpty ? (UTType(identifier)?.preferredFilenameExtension ?? "bin") : source.pathExtension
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

    private func stage(data: Data, fileExtension: String) throws -> URL {
        guard let directory = stagingDirectory else {
            throw NSError(domain: "MuseUpload", code: 2, userInfo: [NSLocalizedDescriptionKey: "missing staging directory"])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
        try data.write(to: destination, options: .atomic)
        return destination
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
