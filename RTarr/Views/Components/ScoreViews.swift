import SwiftUI

enum ScoreChipStyle {
    case fresh
    case rotten
    case audience
    case neutral

    var background: Color {
        switch self {
        case .fresh: return .rtarrFreshBackground
        case .rotten: return .rtarrRottenBackground
        case .audience: return .rtarrAudienceBackground
        case .neutral: return .rtarrNeutralBackground
        }
    }

    var foreground: Color {
        switch self {
        case .fresh: return .rtarrFreshText
        case .rotten: return .rtarrRottenText
        case .audience: return .rtarrAudienceText
        case .neutral: return .rtarrNeutralText
        }
    }
}

/// Light pill chip: 🍅 77% (fresh/rotten colours) or 🍿 88% (amber).
struct ScoreChip: View {
    let icon: String
    let score: Int?
    let style: ScoreChipStyle

    var body: some View {
        HStack(spacing: 4) {
            Text(icon)
                .font(.system(size: 11))
            Text(score.map { "\($0)%" } ?? "—")
                .font(.system(size: 11.5, weight: .bold))
                .monospacedDigit()
        }
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule(style: .continuous).fill(style.background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let name = icon == "🍅" ? "Tomatometer" : "Popcornmeter"
        guard let score else { return "\(name), no score" }
        return "\(name) \(score) percent"
    }
}

/// The Tomatometer + Popcornmeter chips shown on list rows and search results.
struct ScoreChipsRow: View {
    let criticScore: Int?
    let audienceScore: Int?

    var body: some View {
        if criticScore == nil && audienceScore == nil {
            Text("No score yet")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.rtarrNeutralText)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Capsule(style: .continuous).fill(Color.rtarrNeutralBackground))
        } else {
            HStack(spacing: 6) {
                if let criticScore {
                    ScoreChip(icon: "🍅", score: criticScore, style: criticScore >= 60 ? .fresh : .rotten)
                }
                if let audienceScore {
                    ScoreChip(icon: "🍿", score: audienceScore, style: .audience)
                }
            }
        }
    }
}

/// Detail-screen score card: Tomatometer | Popcornmeter with counts and Certified Fresh.
struct ScoreCard: View {
    let criticScore: Int?
    let criticReviews: String?
    let isCertifiedFresh: Bool
    let audienceScore: Int?
    let audienceReviews: String?

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            column(
                icon: "🍅",
                iconBackground: Color.rtarrFreshBackground,
                value: criticScore,
                label: "Tomatometer",
                count: criticReviews,
                footnote: isCertifiedFresh ? "Certified Fresh" : nil
            )
            Rectangle()
                .fill(Color.rtarrSeparator)
                .frame(width: 1)
                .padding(.vertical, 2)
            column(
                icon: "🍿",
                iconBackground: Color.rtarrAudienceBackground,
                value: audienceScore,
                label: "Popcornmeter",
                count: audienceReviews,
                footnote: nil
            )
        }
        .padding(.vertical, 12)
        .rtCard()
    }

    private func column(
        icon: String,
        iconBackground: Color,
        value: Int?,
        label: String,
        count: String?,
        footnote: String?
    ) -> some View {
        HStack(spacing: 9) {
            Text(icon)
                .font(.system(size: 16))
                .frame(width: 34, height: 34)
                .background(Circle().fill(iconBackground))

            VStack(alignment: .leading, spacing: 1) {
                Text(value.map { "\($0)%" } ?? "—")
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.rtarrInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                if let count, !count.isEmpty {
                    Text(count)
                        .font(.system(size: 10.8))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                if let footnote {
                    Text(footnote)
                        .font(.system(size: 10.2, weight: .bold))
                        .foregroundStyle(Color.rtarrFreshText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
