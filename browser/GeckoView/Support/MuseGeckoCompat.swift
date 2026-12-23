import UIKit

/// Compile-time compatibility for the 0.25 engine headers used by the CI cache.
/// The plugin does not call any of these new-window APIs; they only need to
/// satisfy the 0.26 GeckoView source while it is compiled against the older
/// engine distribution.
public struct GeckoDynamicToolbarAnchor {}

extension GeckoViewWindow {
    func snapshot(withScale scale: CGFloat, completion: @escaping (UIImage?) -> Void) {
        completion(nil)
    }

    func pauseComposition() {}

    func resumeComposition(completion: @escaping () -> Void) {
        completion()
    }

    func setContentTranslation(_ translation: CGPoint, clipTop: CGFloat) {}

    func setContentOffsets(
        _ top: CGFloat,
        bottom: CGFloat,
        topInset: CGFloat,
        scrollTopInset: CGFloat,
        bottomInset: CGFloat,
        contentTranslationY: CGFloat,
        anchor: GeckoDynamicToolbarAnchor,
        isAnimating: Bool
    ) {}
}
