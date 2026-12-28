import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    /// Light/dark aware colour from two hex values and optional alphas.
    fileprivate static func adaptive(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        })
    }

    // MARK: - Chrome (follows the system light/dark appearance)

    static let rtarrAccent = Color.adaptive(light: 0xF0381F, dark: 0xFF5A3C)
    static let rtarrBackground = Color.adaptive(light: 0xF2F2F7, dark: 0x000000)
    static let rtarrCard = Color.adaptive(light: 0xFFFFFF, dark: 0x1C1C1E)
    static let rtarrSheetBackground = Color.adaptive(light: 0xFAFAFC, dark: 0x1C1C1E)
    static let rtarrCandidateBackground = Color.adaptive(light: 0xF2F2F7, dark: 0x2C2C2E)
    static let rtarrSelectionBackground = Color.adaptive(light: 0xFFF3EF, dark: 0xFF5A3C, lightAlpha: 1, darkAlpha: 0.16)
    static let rtarrInk = Color.adaptive(light: 0x1C1C1E, dark: 0xF5F5F7)
    static let rtarrBodyText = Color.adaptive(light: 0x3A3A40, dark: 0xD8D8DE)
    static let rtarrSecondaryText = Color.adaptive(light: 0x6C6C70, dark: 0xA1A1A8)
    static let rtarrTertiaryText = Color.adaptive(light: 0x7C7C84, dark: 0x98989F)
    static let rtarrChevron = Color.adaptive(light: 0xB0B0B8, dark: 0x6C6C73)
    static let rtarrGlyphMuted = Color.adaptive(light: 0xB4B4BC, dark: 0x636369)
    static let rtarrSeparator = Color.adaptive(light: 0x3C3C43, dark: 0x545458, lightAlpha: 0.12, darkAlpha: 0.6)
    static let rtarrHairline = Color.adaptive(light: 0x3C3C43, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.10)
    static let rtarrCardBorder = Color.adaptive(light: 0x3C3C43, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.08)
    static let rtarrControlStroke = Color.adaptive(light: 0x3C3C43, dark: 0xFFFFFF, lightAlpha: 0.22, darkAlpha: 0.22)
    static let rtarrControlFill = Color.adaptive(light: 0xFFFFFF, dark: 0x2C2C2E)
    static let rtarrChip = Color.adaptive(light: 0xE7E7ED, dark: 0x2C2C2E)
    static let rtarrGreen = Color.adaptive(light: 0x34C759, dark: 0x30D158)
    static let rtarrSegmentTrack = Color.adaptive(light: 0xE3E3E9, dark: 0x2C2C2E)
    static let rtarrSegmentSelected = Color.adaptive(light: 0xFFFFFF, dark: 0x636366)
    static let rtarrSegmentLabel = Color.adaptive(light: 0x3A3A3F, dark: 0xD1D1D6)
    static let rtarrSnackbarBackground = Color.adaptive(light: 0x1C1C1E, dark: 0x2C2C2E)

    // MARK: - Score chips & status tints

    static let rtarrFreshBackground = Color.adaptive(light: 0xFFEDE7, dark: 0xFF5A3C, lightAlpha: 1, darkAlpha: 0.18)
    static let rtarrFreshText = Color.adaptive(light: 0xC22F10, dark: 0xFF8A75)
    static let rtarrRottenBackground = Color.adaptive(light: 0xE4F5E9, dark: 0x34C759, lightAlpha: 1, darkAlpha: 0.18)
    static let rtarrRottenText = Color.adaptive(light: 0x1E8A45, dark: 0x6FE39B)
    static let rtarrAudienceBackground = Color.adaptive(light: 0xFFF4D3, dark: 0xFFC24B, lightAlpha: 1, darkAlpha: 0.18)
    static let rtarrAudienceText = Color.adaptive(light: 0x8A6000, dark: 0xFFD27A)
    static let rtarrNeutralBackground = Color.adaptive(light: 0xEFEFF3, dark: 0xFFFFFF, lightAlpha: 1, darkAlpha: 0.10)
    static let rtarrNeutralText = Color.adaptive(light: 0x72727A, dark: 0xA1A1A8)

    /// Success / warning aliases used by server badges, pills and banners.
    static let rtarrSuccessBackground = Color.rtarrRottenBackground
    static let rtarrSuccessText = Color.rtarrRottenText
    static let rtarrWarningBackground = Color.rtarrAudienceBackground
    static let rtarrWarningText = Color.rtarrAudienceText
}

/// White (or dark elevated) inset card with the hairline border and soft shadow used across the app.
struct RTCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.rtarrCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.rtarrCardBorder, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.03), radius: 1.5, x: 0, y: 1)
    }
}

extension View {
    func rtCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(RTCardModifier(cornerRadius: cornerRadius))
    }

    /// Constrains content to a comfortable column and centres it on wide screens (iPhone Duo unfolded, iPad).
    func rtReadableWidth(_ maxWidth: CGFloat = 680) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}

/// Filled tomato-red capsule button used for the primary Add action.
struct RTPrimaryButtonStyle: ButtonStyle {
    var tint: Color = .rtarrAccent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(tint.opacity(configuration.isPressed ? 0.82 : 1))
            )
            .shadow(color: tint.opacity(0.24), radius: 10, x: 0, y: 5)
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}
