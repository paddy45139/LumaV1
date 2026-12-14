import SwiftUI
import UIKit

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Design tokens derived from Luma-Referenz.png (warm off-white, forest green, pistachio/peach/lilac accents).
enum Theme {
    static let background = Color(light: 0xF7F3EC, dark: 0x121411)
    static let card = Color(light: 0xFFFFFF, dark: 0x1D201C)
    static let cardSecondary = Color(light: 0xEFEAE0, dark: 0x262A25)
    static let ink = Color(light: 0x1B1F1A, dark: 0xEEF0EA)
    static let inkSecondary = Color(light: 0x5E655C, dark: 0xA9B0A6)
    static let forest = Color(light: 0x1F4D3A, dark: 0x8CC2A0)
    static let onForest = Color(light: 0xFFFFFF, dark: 0x0F1A14)
    static let pistachio = Color(light: 0xC6DDA4, dark: 0x5E7A45)
    static let peach = Color(light: 0xF3C3A0, dark: 0x8C5A3C)
    static let lilac = Color(light: 0xD5CAEC, dark: 0x6B5C8E)
    static let warning = Color(light: 0x9A5B00, dark: 0xF2B65C)
    static let danger = Color(light: 0xB3261E, dark: 0xF2B8B5)

    static let radius: CGFloat = 22
    static let spacing: CGFloat = 16

    static func accent(_ index: Int) -> Color { [pistachio, peach, lilac][index % 3] }
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = Theme.spacing
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = Theme.spacing) -> some View { modifier(CardModifier(padding: padding)) }
    func lumaBackground() -> some View { background(Theme.background.ignoresSafeArea()) }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.onForest)
            .background(Theme.forest.opacity(isEnabled ? 1 : 0.4), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Theme.forest)
            .background(Theme.cardSecondary, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
