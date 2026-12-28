import SwiftUI

/// Poster image with a deterministic gradient placeholder shown while loading, on failure,
/// or when no poster URL is known (e.g. lookup candidates).
struct PosterArtView: View {
    let url: URL?
    let title: String
    let seed: String
    let width: CGFloat
    let height: CGFloat
    var showsTitle: Bool = false
    var cornerRadius: CGFloat = 9

    var body: some View {
        ZStack {
            PosterPlaceholder(title: title, seed: seed, showsTitle: showsTitle)

            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.18))) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: width, height: height)
                .clipped()
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 0.5)
        )
    }
}

/// CSS-mockup-style placeholder art: gradient, sun, oversized initial and optional title.
struct PosterPlaceholder: View {
    let title: String
    let seed: String
    let showsTitle: Bool

    private static let palettes: [(UInt32, UInt32, UInt32)] = [
        (0xE08B3F, 0x341509, 0xFFD28A),
        (0x1C6B45, 0x061C12, 0x43A96B),
        (0x7C2350, 0x1B0710, 0xFFD6E3),
        (0x28494F, 0x060C0E, 0xEFE3C2),
        (0xB53224, 0x1D0504, 0xFFB199),
        (0x3F2A6E, 0x090514, 0x9A6CF0),
        (0x1C7F8C, 0x06141C, 0xFFB45C),
        (0x8A5A3B, 0x1C0F08, 0xF3D9A4),
        (0xC42A2A, 0x0A1536, 0xFFD6C9),
        (0x2E2546, 0x08060F, 0xE7B95C),
        (0x0F5566, 0x04121A, 0xA8E3EC),
        (0x31465E, 0x080D14, 0x9DC2E8),
        (0xD7A53B, 0x2E1C09, 0xFFE3A1)
    ]

    var body: some View {
        GeometryReader { geometry in
            let palette = Self.palettes[paletteIndex(seed.isEmpty ? title : seed)]
            let size = geometry.size
            ZStack {
                LinearGradient(
                    colors: [Color(hex: palette.0), Color(hex: palette.1)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color(hex: palette.2).opacity(0.85))
                    .frame(width: size.width * 0.34, height: size.width * 0.34)
                    .position(x: size.width * 0.68, y: size.height * 0.26)

                Text(initial)
                    .font(.system(size: size.height * 0.55, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.13))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)

                if showsTitle {
                    Text(title.uppercased())
                        .font(.system(size: max(9, size.height * 0.085), weight: .heavy))
                        .tracking(0.5)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.45), radius: 5, x: 0, y: 2)
                        .padding(.horizontal, size.width * 0.08)
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.36)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private var initial: String {
        let character = title.first(where: { $0.isLetter || $0.isNumber }) ?? "?"
        return String(character).uppercased()
    }

    private func paletteIndex(_ value: String) -> Int {
        var hash: UInt64 = 1469598103934665603
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return Int(hash % UInt64(Self.palettes.count))
    }
}
