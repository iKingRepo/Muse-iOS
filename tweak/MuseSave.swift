import UIKit
import Photos
import UniformTypeIdentifiers
import GeckoView

@MainActor
final class MuseSaver: NSObject {
    static let shared = MuseSaver()

    private enum Destination {
        case photos
        case files
    }

    private var hudView: UIView?

    // MARK: - Context Menu

    func handleContextMenu(session: GeckoSession, screenX: Int, screenY: Int, element: ContextElement) {
        let imageSource = (element.srcUri ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let link = (element.linkUri ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var isImage = false
        if case .image = element.type { isImage = true }
        guard (isImage && !imageSource.isEmpty) || !link.isEmpty else { return }

        MuseWeb.shared.pageController?.closeSidebar(animated: false)
        guard let presenter = topPresenter() else { return }
        let referrer = MuseConfig.lastURL
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if isImage && !imageSource.isEmpty {
            sheet.addAction(UIAlertAction(title: "保存图片到相册", style: .default) { [weak self] _ in
                self?.fetchAndSaveImage(imageSource, referrer: referrer, destination: .photos)
            })
            sheet.addAction(UIAlertAction(title: "保存图片到文件夹", style: .default) { [weak self] _ in
                self?.fetchAndSaveImage(imageSource, referrer: referrer, destination: .files)
            })
        }
        if !link.isEmpty {
            sheet.addAction(UIAlertAction(title: "复制链接", style: .default) { _ in
                UIPasteboard.general.string = link
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        configurePopover(sheet, presenter: presenter, screenX: screenX, screenY: screenY)
        presenter.present(sheet, animated: true)
    }

    private func fetchAndSaveImage(_ source: String, referrer: String?, destination: Destination) {
        showHUD("正在获取图片…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            var data: Data?
            if source.hasPrefix("data:") {
                data = Self.decodeDataURL(source)
            } else if source.hasPrefix("file:") {
                if let url = URL(string: source) {
                    data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
                }
            } else {
                var request = WebRequest(uri: source)
                request.referrer = referrer
                if let response = try? await GeckoWebExecutor.fetch(request),
                   let body = response.body {
                    data = await Task.detached(priority: .userInitiated) { Self.readAll(body) }.value
                }
            }
            self.hideHUD()
            guard let data, !data.isEmpty else {
                self.showAlert(title: "保存失败", message: "无法获取图片内容，请稍后重试。")
                return
            }
            let name = Self.imageFileName(from: source, data: data)
            switch destination {
            case .photos:
                self.saveDataToPhotos(data)
            case .files:
                self.saveDataToFiles(data, name: name)
            }
        }
    }

    // MARK: - External Response

    func handleExternalResponse(session: GeckoSession, response: WebResponse) {
        let mime = Self.mimeType(of: response)
        let name = Self.fileName(for: response, mime: mime)
        museLog("external response uri=\(response.uri) mime=\(mime) name=\(name)")
        guard let body = response.body else {
            showAlert(title: "下载失败", message: "文件没有内容。")
            return
        }
        MuseWeb.shared.pageController?.closeSidebar(animated: false)
        showHUD("正在准备文件…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            let fileURL = await Task.detached(priority: .userInitiated) {
                Self.readToTempFile(body, name: name)
            }.value
            self.hideHUD()
            guard let fileURL else {
                self.showAlert(title: "下载失败", message: "无法读取文件内容。")
                return
            }
            self.presentSaveChoice(fileURL: fileURL, name: name, mime: mime)
        }
    }

    private func presentSaveChoice(fileURL: URL, name: String, mime: String) {
        let lowerMime = mime.lowercased()
        let isImage = lowerMime.hasPrefix("image/") || Self.sniffImageFile(fileURL)
        let isVideo = lowerMime.hasPrefix("video/") || Self.sniffVideoFile(fileURL)
        guard let presenter = topPresenter() else { return }
        let sheet = UIAlertController(title: "保存「\(name)」", message: "选择保存位置", preferredStyle: .actionSheet)
        if isImage {
            sheet.addAction(UIAlertAction(title: "保存到相册", style: .default) { [weak self] _ in
                if let image = UIImage(contentsOfFile: fileURL.path) {
                    self?.saveImageToPhotos(image)
                } else {
                    self?.showAlert(title: "保存失败", message: "图片格式不支持。")
                }
            })
        }
        if isVideo {
            sheet.addAction(UIAlertAction(title: "保存到相册", style: .default) { [weak self] _ in
                self?.saveVideoToPhotos(fileURL)
            })
        }
        sheet.addAction(UIAlertAction(title: "保存到文件夹", style: .default) { [weak self] _ in
            self?.presentDocumentPicker(fileURL)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        configureSheetOnPad(sheet, presenter: presenter)
        presenter.present(sheet, animated: true)
    }

    // MARK: - Saving

    private func saveDataToPhotos(_ data: Data) {
        guard let image = UIImage(data: data) else {
            showAlert(title: "保存失败", message: "图片格式不支持。")
            return
        }
        saveImageToPhotos(image)
    }

    private func saveImageToPhotos(_ image: UIImage) {
        showHUD("正在保存到相册…")
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            Task { @MainActor in
                guard status == .authorized || status == .limited else {
                    self?.hideHUD()
                    self?.showAlert(title: "无法保存到相册", message: "请到系统设置中允许 Reynard 添加照片。")
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }) { success, error in
                    Task { @MainActor in
                        self?.hideHUD()
                        if success {
                            self?.showToast("已保存到相册")
                        } else {
                            self?.showAlert(title: "保存失败", message: error?.localizedDescription ?? "未知错误")
                        }
                    }
                }
            }
        }
    }

    private func saveVideoToPhotos(_ url: URL) {
        showHUD("正在保存到相册…")
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            Task { @MainActor in
                guard status == .authorized || status == .limited else {
                    self?.hideHUD()
                    self?.showAlert(title: "无法保存到相册", message: "请到系统设置中允许 Reynard 添加照片。")
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }) { success, error in
                    Task { @MainActor in
                        self?.hideHUD()
                        if success {
                            self?.showToast("已保存到相册")
                        } else {
                            self?.showAlert(title: "保存失败", message: error?.localizedDescription ?? "未知错误")
                        }
                    }
                }
            }
        }
    }

    private func saveDataToFiles(_ data: Data, name: String) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuseSave-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(Self.sanitize(name))
            try data.write(to: url, options: .atomic)
            presentDocumentPicker(url)
        } catch {
            showAlert(title: "保存失败", message: error.localizedDescription)
        }
    }

    private func presentDocumentPicker(_ url: URL) {
        guard let presenter = topPresenter() else { return }
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.shouldShowFileExtensions = true
        presenter.present(picker, animated: true)
    }

    // MARK: - UI Helpers

    private func topPresenter() -> UIViewController? {
        guard let vc = MuseWeb.shared.pageController else { return nil }
        var top: UIViewController = vc
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }

    private func configurePopover(_ sheet: UIAlertController, presenter: UIViewController, screenX: Int, screenY: Int) {
        guard let popover = sheet.popoverPresentationController else { return }
        popover.sourceView = presenter.view
        let point = presenter.view.convert(CGPoint(x: CGFloat(screenX), y: CGFloat(screenY)), from: UIScreen.main.coordinateSpace)
        popover.sourceRect = CGRect(x: point.x, y: point.y, width: 1, height: 1)
        popover.permittedArrowDirections = []
    }

    private func configureSheetOnPad(_ sheet: UIAlertController, presenter: UIViewController) {
        guard let popover = sheet.popoverPresentationController else { return }
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        popover.permittedArrowDirections = []
    }

    private func showAlert(title: String, message: String) {
        guard let presenter = topPresenter() else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        presenter.present(alert, animated: true)
    }

    func showHUD(_ text: String) {
        hideHUD()
        guard let root = MuseWeb.shared.pageController?.view else { return }
        let hud = UIView()
        hud.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        hud.layer.cornerRadius = 14
        hud.translatesAutoresizingMaskIntoConstraints = false
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = .white
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        hud.addSubview(spinner)
        hud.addSubview(label)
        root.addSubview(hud)
        NSLayoutConstraint.activate([
            hud.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            hud.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            spinner.topAnchor.constraint(equalTo: hud.topAnchor, constant: 14),
            spinner.centerXAnchor.constraint(equalTo: hud.centerXAnchor),
            label.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: hud.bottomAnchor, constant: -12),
            label.leadingAnchor.constraint(equalTo: hud.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: hud.trailingAnchor, constant: -16),
        ])
        hudView = hud
    }

    func hideHUD() {
        hudView?.removeFromSuperview()
        hudView = nil
    }

    func showToast(_ text: String) {
        guard let root = MuseWeb.shared.pageController?.view else { return }
        let container = UIView()
        container.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        container.layer.cornerRadius = 12
        container.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        root.addSubview(container)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            container.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            container.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            container.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, constant: -48),
        ])
        container.alpha = 0
        UIView.animate(withDuration: 0.2) { container.alpha = 1 }
        UIView.animate(withDuration: 0.25, delay: 1.6, options: [.curveEaseOut]) {
            container.alpha = 0
        } completion: { _ in
            container.removeFromSuperview()
        }
    }

    // MARK: - Helpers

    nonisolated private static func readAll(_ input: InputStream) -> Data? {
        input.open()
        defer { input.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = input.read(&buffer, maxLength: buffer.count)
            if count < 0 { return nil }
            if count == 0 { return data }
            data.append(buffer, count: count)
        }
    }

    nonisolated private static func readToTempFile(_ input: InputStream, name: String) -> URL? {
        input.open()
        defer { input.close() }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuseSave-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let url = directory.appendingPathComponent(name)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { return nil }
        guard let output = FileHandle(forWritingAtPath: url.path) else { return nil }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = input.read(&buffer, maxLength: buffer.count)
            if count < 0 {
                try? output.close()
                return nil
            }
            if count == 0 { break }
            output.write(Data(buffer[0..<count]))
        }
        try? output.close()
        return url
    }

    nonisolated private static func decodeDataURL(_ value: String) -> Data? {
        guard let comma = value.firstIndex(of: ",") else { return nil }
        let header = value[..<comma].lowercased()
        let payload = String(value[value.index(after: comma)...])
        if header.contains(";base64") {
            return Data(base64Encoded: payload)
        }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }

    nonisolated private static func mimeType(of response: WebResponse) -> String {
        let value = response.header("Content-Type") ?? ""
        return value.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    }

    nonisolated private static func fileName(for response: WebResponse, mime: String) -> String {
        if let disposition = response.header("Content-Disposition"),
           let name = captureFilename(disposition) {
            return sanitize(name)
        }
        if let url = URL(string: response.uri) {
            let last = url.lastPathComponent
            if !last.isEmpty && last != "/" {
                return sanitize(last)
            }
        }
        let ext = UTType(mimeType: mime)?.preferredFilenameExtension ?? "bin"
        return "muse-file-\(Int(Date().timeIntervalSince1970)).\(ext)"
    }

    nonisolated private static func captureFilename(_ value: String) -> String? {
        if let regex = try? NSRegularExpression(pattern: "filename\\*\\s*=\\s*utf-8'[^']*'([^;\\s]*)", options: .caseInsensitive),
           let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
           let range = Range(match.range(at: 1), in: value) {
            return String(value[range]).removingPercentEncoding
        }
        if let regex = try? NSRegularExpression(pattern: "filename\\s*=\\s*(?:\"([^\"]*)\"|([^;]*))", options: .caseInsensitive),
           let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) {
            if let range = Range(match.range(at: 1), in: value) { return String(value[range]) }
            if let range = Range(match.range(at: 2), in: value) {
                return String(value[range]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    nonisolated private static func sanitize(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.components(separatedBy: CharacterSet(charactersIn: "/\\:\0")).joined(separator: "_")
        return cleaned.isEmpty ? "muse-file" : String(cleaned.prefix(120))
    }

    nonisolated private static func imageFileName(from source: String, data: Data) -> String {
        if let url = URL(string: source), !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" {
            let last = sanitize(url.lastPathComponent)
            if last.contains(".") { return last }
        }
        return "muse-image-\(Int(Date().timeIntervalSince1970)).\(extensionForData(data))"
    }

    nonisolated private static func extensionForData(_ data: Data) -> String {
        if data.count >= 3, data[0] == 0xFF, data[1] == 0xD8, data[2] == 0xFF { return "jpg" }
        if data.count >= 8, data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if data.count >= 4, data.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if data.count >= 12, data[0..<4] == Data([0x52, 0x49, 0x46, 0x46]), data[8..<12] == Data([0x57, 0x45, 0x42, 0x50]) {
            return "webp"
        }
        return "png"
    }

    nonisolated private static func sniffImageFile(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        let data = (try? handle.read(upToCount: 12)) ?? Data()
        try? handle.close()
        if data.count >= 3, data[0] == 0xFF, data[1] == 0xD8, data[2] == 0xFF { return true }
        if data.count >= 8, data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return true }
        if data.count >= 4, data.starts(with: [0x47, 0x49, 0x46]) { return true }
        if data.count >= 12, data[0..<4] == Data([0x52, 0x49, 0x46, 0x46]), data[8..<12] == Data([0x57, 0x45, 0x42, 0x50]) {
            return true
        }
        let ext = url.pathExtension.lowercased()
        return ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif"].contains(ext)
    }

    nonisolated private static func sniffVideoFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mov", "m4v", "3gp"].contains(ext)
    }
}
