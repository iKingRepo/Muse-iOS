import UIKit
import SwiftUI

enum MuseHaptics {
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    static func error() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
    }
}

enum MusePressMetrics {
    static let rowScale: CGFloat = 0.985
    static let buttonScale: CGFloat = 0.96
    static let iconScale: CGFloat = 0.94
    static let duration: Double = 0.12
}

struct MusePressButtonStyle: ButtonStyle {
    var scale: CGFloat = MusePressMetrics.buttonScale

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: MusePressMetrics.duration), value: configuration.isPressed)
    }
}

struct MusePressRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? MusePressMetrics.rowScale : 1)
            .opacity(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: MusePressMetrics.duration), value: configuration.isPressed)
    }
}

struct MuseCircleIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var size: CGFloat = 34

    var body: some View {
        Button {
            MuseHaptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(MuseTheme.iconPrimary))
                .frame(width: size, height: size)
                .background(Circle().fill(Color(MuseTheme.sidebarFill)))
                .contentShape(Circle())
        }
        .buttonStyle(MusePressButtonStyle(scale: MusePressMetrics.iconScale))
        .accessibilityLabel(Text(label))
    }
}
