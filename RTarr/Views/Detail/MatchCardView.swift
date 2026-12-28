import SwiftUI

enum MatchPreviewState {
    case loading
    case ready(ArrCandidate)
    case ambiguous([ArrCandidate])
    case needsSetup(service: ArrService, message: String)
    case failed(String)
    case notFound
}

/// Detail-screen card that shows what will be added to Radarr/Sonarr (id + defaults) before the user commits.
struct MatchCardView: View {
    let kind: RTMediaKind
    let state: MatchPreviewState
    let added: AddedRecord?
    let settings: SettingsStore
    let qualityName: String
    let qualityOptions: [ArrQualityProfile]
    let selectedQualityProfileID: Int?
    let onSelectQualityProfile: (Int) -> Void
    let onChange: () -> Void
    let onRetry: () -> Void

    private var service: ArrService { kind == .movie ? .radarr : .sonarr }

    private struct MatchRow {
        let title: String
        let subtitle: String
        let seed: String
    }

    private var row: MatchRow? {
        if let added {
            return MatchRow(title: added.displayName, subtitle: added.externalIDLabel, seed: added.externalIDLabel)
        }
        switch state {
        case .ready(let candidate):
            return MatchRow(title: candidate.displayTitle, subtitle: candidate.externalIDLabel, seed: candidate.id)
        case .ambiguous(let candidates):
            if let first = candidates.first {
                return MatchRow(title: first.displayTitle, subtitle: first.externalIDLabel, seed: first.id)
            }
            return nil
        default:
            return nil
        }
    }

    private struct Pill {
        let text: String
        let background: Color
        let foreground: Color
        let icon: String?
    }

    private var pill: Pill? {
        if let added {
            return Pill(
                text: added.alreadyInLibrary ? "In library" : "Added",
                background: Color.rtarrSuccessBackground,
                foreground: Color.rtarrSuccessText,
                icon: added.alreadyInLibrary ? nil : "checkmark"
            )
        }
        switch state {
        case .ready(let candidate):
            if candidate.libraryID != nil {
                return Pill(text: "In library", background: Color.rtarrSuccessBackground, foreground: Color.rtarrSuccessText, icon: nil)
            }
            return Pill(text: "Auto-matched", background: Color.rtarrSuccessBackground, foreground: Color.rtarrSuccessText, icon: "checkmark")
        case .ambiguous(let candidates):
            if candidates.first?.libraryID != nil {
                return Pill(text: "In library?", background: Color.rtarrSuccessBackground, foreground: Color.rtarrSuccessText, icon: nil)
            }
            return Pill(text: "Needs a pick", background: Color.rtarrWarningBackground, foreground: Color.rtarrWarningText, icon: nil)
        default:
            return nil
        }
    }

    private var facts: [(String, String)] {
        let quality = added?.profileName ?? qualityName
        if kind == .movie {
            return [
                ("Quality", quality),
                ("Root", added?.rootPath ?? settings.radarrRootFolderPath ?? "—"),
                ("Availability", settings.radarrAvailability.label),
                ("Search on add", settings.radarrSearchOnAdd ? "On" : "Off")
            ]
        }
        return [
            ("Quality", quality),
            ("Monitor", settings.sonarrMonitor.label),
            ("Root", added?.rootPath ?? settings.sonarrRootFolderPath ?? "—"),
            ("Search missing", settings.sonarrSearchMissing ? "On" : "Off")
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text("Match in \(service.displayName)")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.0)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.rtarrTertiaryText)
                Spacer(minLength: 4)
                if let pill {
                    HStack(spacing: 4) {
                        if let icon = pill.icon {
                            Image(systemName: icon).font(.system(size: 9, weight: .bold))
                        }
                        Text(pill.text).font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(pill.foreground)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule(style: .continuous).fill(pill.background))
                }
            }

            if let row {
                HStack(spacing: 10) {
                    PosterArtView(
                        url: nil,
                        title: row.title,
                        seed: row.seed,
                        width: 36,
                        height: 54,
                        showsTitle: false,
                        cornerRadius: 7
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.title)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                            .lineLimit(1)
                        Text(row.subtitle)
                            .font(.system(size: 11.8))
                            .foregroundStyle(Color.rtarrTertiaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if added == nil, case .ready = state {
                        Button("Change", action: onChange)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.rtarrAccent)
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 9)

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.rtarrHairline)
                        .frame(height: 1)
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12, alignment: .leading),
                            GridItem(.flexible(), spacing: 12, alignment: .leading)
                        ],
                        alignment: .leading,
                        spacing: 7
                    ) {
                        ForEach(facts, id: \.0) { fact in
                            if fact.0 == "Quality", added == nil, !qualityOptions.isEmpty {
                                qualityMenu(currentName: fact.1)
                            } else {
                                HStack(spacing: 4) {
                                    Text(fact.0).foregroundStyle(Color.rtarrTertiaryText)
                                    Spacer(minLength: 4)
                                    Text(fact.1)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Color.rtarrInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .font(.system(size: 12))
                            }
                        }
                    }
                    .padding(.top, 10)
                }
                .padding(.top, 11)
            } else {
                messageView
                    .padding(.top, 8)
            }
        }
        .padding(13)
        .rtCard()
    }

    /// Interactive "Quality" fact: pick a server quality profile for this add (defaults to the
    /// one chosen in Settings). Hidden once the title is added.
    private func qualityMenu(currentName: String) -> some View {
        Menu {
            ForEach(qualityOptions) { profile in
                Button {
                    onSelectQualityProfile(profile.id)
                } label: {
                    if profile.id == selectedQualityProfileID {
                        Label(profile.name, systemImage: "checkmark")
                    } else {
                        Text(profile.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("Quality").foregroundStyle(Color.rtarrTertiaryText)
                Spacer(minLength: 4)
                Text(currentName)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.rtarrInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.rtarrAccent)
            }
            .font(.system(size: 12))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("quality-profile-picker")
        .accessibilityLabel("Quality profile: \(currentName)")
    }

    @ViewBuilder
    private var messageView: some View {
        switch state {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(.rtarrAccent)
                Text("Checking \(service.displayName)…")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
        case .needsSetup(_, let message):
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text("Couldn't check \(service.displayName): \(message)")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again", action: onRetry)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.rtarrAccent)
                    .buttonStyle(.plain)
            }
        case .notFound:
            Text("No matches found in \(service.displayName). Tap Choose Match to browse lookup results.")
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        case .ready, .ambiguous:
            EmptyView()
        }
    }
}
