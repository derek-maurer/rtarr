import SwiftUI

/// Bottom sheet shown when Sonarr/Radarr lookup is ambiguous (or when the user taps Change).
/// Mirrors mockup B7: best match preselected, radio selection, primary Add button, "None of these".
struct MatchPickerSheet: View {
    let choice: PendingChoice

    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings
    @State private var selectedID: String

    init(choice: PendingChoice) {
        self.choice = choice
        _selectedID = State(initialValue: choice.candidates.first?.id ?? "")
    }

    private var selected: ArrCandidate? {
        choice.candidates.first(where: { $0.id == selectedID }) ?? choice.candidates.first
    }

    private var serviceName: String { choice.request.service.displayName }

    private var heading: String {
        choice.request.kind == .movie ? "Choose the right movie" : "Choose the right show"
    }

    private var addTitle: String {
        guard let selected else { return "Add to \(serviceName)" }
        return "Add \(selected.displayTitle) to \(serviceName)"
    }

    private var profiles: [ArrQualityProfile] {
        appModel.qualityProfiles(for: choice.request.service)
    }

    private var selectedProfileID: Int? {
        appModel.effectiveQualityProfileID(for: choice.request.service, mediaURL: choice.request.mediaURL)
    }

    private var selectedProfileName: String? {
        appModel.effectiveQualityProfileName(for: choice.request.service, mediaURL: choice.request.mediaURL)
    }

    @ViewBuilder
    private var profilePickerRow: some View {
        if !profiles.isEmpty {
            HStack(spacing: 8) {
                Text("Quality profile")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
                Spacer(minLength: 8)
                Menu {
                    ForEach(profiles) { profile in
                        Button {
                            appModel.setQualityProfileOverride(profile.id, for: choice.request.mediaURL)
                        } label: {
                            if profile.id == selectedProfileID {
                                Label(profile.name, systemImage: "checkmark")
                            } else {
                                Text(profile.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedProfileName ?? "Select")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.rtarrChevron)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("picker-quality-profile")
                .accessibilityLabel("Quality profile: \(selectedProfileName ?? "Select")")
            }
            .padding(.horizontal, 4)
        }
    }

    private var defaultsCaption: String {
        if selected?.isInLibrary == true {
            return "Already in your \(serviceName) library"
        }
        switch choice.request.kind {
        case .movie:
            let search = settings.radarrSearchOnAdd ? "on" : "off"
            return "Availability \(settings.radarrAvailability.label.lowercased()) · Search on add \(search)"
        case .tvSeries:
            let search = settings.sonarrSearchMissing ? "on" : "off"
            return "Monitor \(settings.sonarrMonitor.label.lowercased()) · Search missing \(search)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(heading)
                    .font(.system(size: 21, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.rtarrInk)
                Text("\(serviceName) found \(choice.candidates.count) \(choice.candidates.count == 1 ? "match" : "matches") for “\(choice.request.title)”")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 4)
            .padding(.top, 18)
            .padding(.bottom, 14)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(choice.candidates) { candidate in
                        candidateCard(candidate, isBest: candidate.id == choice.candidates.first?.id)
                    }
                }
                .padding(.top, 8) // room for the "Best match" badge
                .padding(.bottom, 4)
            }

            VStack(spacing: 8) {
                profilePickerRow
                if let selected, selected.isInLibrary {
                    Label("Already in \(serviceName)", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(Color.rtarrSuccessText)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(Color.rtarrSuccessBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(Color.rtarrGreen.opacity(0.45), lineWidth: 1)
                        )
                } else {
                    Button {
                        guard let selected else { return }
                        appModel.confirmChoice(selected)
                    } label: {
                        Label(addTitle, systemImage: "plus")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .buttonStyle(RTPrimaryButtonStyle())
                    .disabled(selected == nil)
                }

                Text(defaultsCaption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.rtarrSecondaryText)

                Button("None of these") {
                    appModel.cancelChoice()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.rtarrSecondaryText)
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(Color.rtarrSheetBackground.ignoresSafeArea())
        .presentationDetents([.fraction(0.66), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
        .presentationBackground(Color.rtarrSheetBackground)
    }

    private func candidateCard(_ candidate: ArrCandidate, isBest: Bool) -> some View {
        let isSelected = candidate.id == selectedID
        return Button {
            selectedID = candidate.id
        } label: {
            HStack(alignment: .center, spacing: 11) {
                PosterArtView(
                    url: nil,
                    title: candidate.title,
                    seed: candidate.id,
                    width: 48,
                    height: 72,
                    showsTitle: false,
                    cornerRadius: 10
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(candidate.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                            .lineLimit(1)
                        if candidate.isInLibrary {
                            Text("In \(serviceName)")
                                .font(.system(size: 9.5, weight: .bold))
                                .textCase(.uppercase)
                                .tracking(0.3)
                                .foregroundStyle(Color.rtarrSuccessText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule(style: .continuous).fill(Color.rtarrSuccessBackground))
                                .fixedSize()
                        }
                    }
                    Text(candidate.subtitleLine)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrTertiaryText)
                        .lineLimit(1)
                    if let overview = candidate.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 2)
                    }
                }

                Spacer(minLength: 0)

                ZStack {
                    Circle().fill(isSelected ? Color.rtarrAccent : Color.rtarrControlFill)
                    Circle().stroke(isSelected ? Color.rtarrAccent : Color.rtarrControlStroke, lineWidth: 1.5)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isSelected ? Color.rtarrSelectionBackground : Color.rtarrCandidateBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isSelected ? Color.rtarrAccent : Color.clear, lineWidth: 1.5)
            )
            .overlay(alignment: .topTrailing) {
                if isBest {
                    Text("Best match")
                        .font(.system(size: 9.5, weight: .heavy))
                        .textCase(.uppercase)
                        .tracking(0.5)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.rtarrAccent))
                        .offset(x: -10, y: -8)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("candidate-\(candidate.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
