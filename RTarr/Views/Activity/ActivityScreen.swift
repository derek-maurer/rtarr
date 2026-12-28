import SwiftUI

enum ActivitySection: String, CaseIterable, Identifiable {
    case queue
    case schedule
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .queue: return "Queue"
        case .schedule: return "Schedule"
        case .library: return "Library"
        }
    }
}

/// Activity tab: live Sonarr/Radarr download queue, upcoming TV/movie release schedule, and the
/// synced server library.
struct ActivityScreen: View {
    @Environment(AppModel.self) private var appModel

    @State private var section: ActivitySection = .queue
    @State private var serverPath: [ServerDetailRoute] = []

    var body: some View {
        NavigationStack(path: $serverPath) {
            ZStack {
                Color.rtarrBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    header
                    RTSegmentedControl(options: ActivitySection.allCases, selection: $section) { $0.title }
                        .padding(.horizontal, 20)
                    switch section {
                    case .queue:
                        QueueTabContent()
                    case .schedule:
                        ScheduleTabContent()
                    case .library:
                        LibraryScreen(embedded: true, onOpenServer: { serverPath.append($0) })
                    }
                }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ServerDetailRoute.self) { route in
                ServerDetailView(route: route)
            }
        }
        .tint(.rtarrAccent)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Activity")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(Color.rtarrInk)
            Spacer()
            Button {
                Task {
                    switch section {
                    case .queue: await appModel.refreshQueue()
                    case .schedule: await appModel.refreshSchedule()
                    case .library: await appModel.refreshLibraries()
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.rtarrControlFill))
                    .overlay(Circle().stroke(Color.rtarrCardBorder, lineWidth: 1))
                    .shadow(color: .black.opacity(0.05), radius: 1.5, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh")
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }
}

// MARK: - Queue

private struct QueueTabContent: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    private var anyConfigured: Bool { settings.sonarrConfigured || settings.radarrConfigured }

    private var errorMessages: [String] {
        ArrService.allCases.compactMap { service in
            appModel.queueErrors[service].map { "\(service.displayName): \($0)" }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                metaRow
                content
            }
            .padding(.bottom, 28)
        }
        .refreshable {
            await appModel.refreshQueue()
        }
        .task(id: appModel.selectedTab) {
            guard appModel.selectedTab == .activity else { return }
            await appModel.refreshQueue()
        }
        .task {
            // While the queue is on screen, poll every 5 seconds so progress stays live.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                if appModel.selectedTab == .activity {
                    await appModel.refreshQueue()
                }
            }
        }
    }

    private var metaRow: some View {
        HStack {
            Text(metaLeft)
            Spacer()
            Text(metaRight)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Color.rtarrSecondaryText)
        .padding(.horizontal, 22)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    private var metaLeft: String {
        guard anyConfigured else { return "Servers not connected" }
        if let updated = appModel.queueUpdatedAt {
            return "Updated \(updated.formatted(date: .omitted, time: .shortened))"
        }
        return "Refreshing…"
    }

    private var metaRight: String {
        guard !appModel.queueItems.isEmpty else { return "" }
        return "\(appModel.queueItems.count) in queue"
    }

    @ViewBuilder
    private var content: some View {
        if !anyConfigured {
            ActivityPromptCard(
                icon: "externaldrive.badge.questionmark",
                title: "Connect Sonarr or Radarr in Settings",
                detail: "Active downloads and upcoming releases will show up here.",
                actionTitle: "Open Settings",
                action: { appModel.selectedTab = .settings }
            )
        } else if appModel.queueItems.isEmpty {
            if let firstError = errorMessages.first, appModel.queueUpdatedAt == nil {
                ActivityPromptCard(
                    icon: "wifi.exclamationmark",
                    title: "Couldn't load the queue",
                    detail: firstError,
                    actionTitle: "Try Again",
                    action: { Task { await appModel.refreshQueue() } }
                )
            } else if appModel.queueUpdatedAt == nil {
                ActivityPromptCard(
                    title: "Checking the download queue…",
                    detail: "Looking at Sonarr and Radarr.",
                    isLoading: true
                )
            } else {
                ActivityPromptCard(
                    icon: "checkmark.circle",
                    title: "Nothing in the queue",
                    detail: "Sonarr and Radarr aren't downloading anything right now."
                )
            }
        } else {
            LazyVStack(spacing: 12) {
                ForEach(appModel.queueItems) { item in
                    QueueItemCard(item: item)
                }
                if !errorMessages.isEmpty {
                    Text(errorMessages.joined(separator: "\n"))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.rtarrFreshText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

private struct QueueItemCard: View {
    let item: QueueItem

    var body: some View {
        let status = item.statusDisplay
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ServiceIconTile(service: item.service, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayTitleWithYear)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                        .lineLimit(1)
                    if let episodeLine = item.episodeLine {
                        Text(episodeLine)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                QueueStatusBadge(label: status.label, style: status.style)
            }

            if let progress = item.progress {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.rtarrSegmentTrack)
                        Capsule()
                            .fill(status.style.barColor)
                            .frame(width: max(0, geometry.size.width * progress))
                    }
                }
                .frame(height: 5)
            }

            if let statsLine = item.statsLine {
                Text(statsLine)
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .lineLimit(1)
            }

            if let release = item.releaseTitle {
                Text(release)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.rtarrTertiaryText)
                    .lineLimit(1)
            }

            if let error = item.errorText {
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.rtarrFreshText)
                    .lineLimit(2)
            }

            if let clientLine = item.clientLine {
                Text(clientLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.rtarrTertiaryText)
                    .lineLimit(1)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rtCard()
    }
}

private struct QueueStatusBadge: View {
    let label: String
    let style: QueueStatusStyle

    var body: some View {
        HStack(spacing: 4) {
            if style == .downloading {
                Circle()
                    .fill(style.foregroundColor)
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(style.foregroundColor)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule(style: .continuous).fill(style.backgroundColor))
    }
}

extension QueueStatusStyle {
    var foregroundColor: Color {
        switch self {
        case .downloading: return .rtarrFreshText
        case .queued: return .rtarrNeutralText
        case .done: return .rtarrSuccessText
        case .failed: return .rtarrFreshText
        case .warning: return .rtarrWarningText
        }
    }

    var backgroundColor: Color {
        switch self {
        case .downloading: return .rtarrFreshBackground
        case .queued: return .rtarrNeutralBackground
        case .done: return .rtarrSuccessBackground
        case .failed: return .rtarrFreshBackground
        case .warning: return .rtarrWarningBackground
        }
    }

    var barColor: Color {
        switch self {
        case .downloading, .queued: return .rtarrAccent
        case .done: return .rtarrGreen
        case .failed: return .rtarrAccent
        case .warning: return .rtarrAudienceText
        }
    }
}

// MARK: - Schedule

private struct ScheduleTabContent: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    private var anyConfigured: Bool { settings.sonarrConfigured || settings.radarrConfigured }

    private var groups: [ScheduleDayGroup] {
        ScheduleDayGroup.groups(appModel.scheduleEvents)
    }

    private var errorMessages: [String] {
        ArrService.allCases.compactMap { service in
            appModel.scheduleErrors[service].map { "\(service.displayName): \($0)" }
        }
    }

    private var episodeCount: Int {
        appModel.scheduleEvents.filter {
            if case .tvEpisode = $0.kind { return true }
            return false
        }.count
    }

    private var movieCount: Int {
        appModel.scheduleEvents.filter {
            if case .movieRelease = $0.kind { return true }
            return false
        }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                metaRow
                content
            }
            .padding(.bottom, 28)
        }
        .refreshable {
            await appModel.refreshSchedule()
        }
        .task(id: appModel.selectedTab) {
            guard appModel.selectedTab == .activity else { return }
            await appModel.refreshSchedule()
        }
    }

    private var metaRow: some View {
        HStack {
            Text(metaLeft)
            Spacer()
            Text(metaRight)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Color.rtarrSecondaryText)
        .padding(.horizontal, 22)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    private var metaLeft: String {
        guard anyConfigured else { return "Servers not connected" }
        if let updated = appModel.scheduleUpdatedAt {
            return "Next \(AppModel.scheduleWindowDays) days · \(updated.formatted(date: .omitted, time: .shortened))"
        }
        return "Refreshing…"
    }

    private var metaRight: String {
        guard !appModel.scheduleEvents.isEmpty else { return "" }
        return "\(episodeCount) episodes · \(movieCount) releases"
    }

    @ViewBuilder
    private var content: some View {
        if !anyConfigured {
            ActivityPromptCard(
                icon: "externaldrive.badge.questionmark",
                title: "Connect Sonarr or Radarr in Settings",
                detail: "Upcoming episodes and movie releases will show up here.",
                actionTitle: "Open Settings",
                action: { appModel.selectedTab = .settings }
            )
        } else if appModel.scheduleEvents.isEmpty {
            if let firstError = errorMessages.first, appModel.scheduleUpdatedAt == nil {
                ActivityPromptCard(
                    icon: "wifi.exclamationmark",
                    title: "Couldn't load the schedule",
                    detail: firstError,
                    actionTitle: "Try Again",
                    action: { Task { await appModel.refreshSchedule() } }
                )
            } else if appModel.scheduleUpdatedAt == nil {
                ActivityPromptCard(
                    title: "Loading the schedule…",
                    detail: "Checking Sonarr and Radarr for upcoming releases.",
                    isLoading: true
                )
            } else {
                ActivityPromptCard(
                    icon: "calendar",
                    title: "Nothing scheduled",
                    detail: "No upcoming episodes or movie releases in the next \(AppModel.scheduleWindowDays) days."
                )
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(ScheduleDayGroup.title(for: group.day))
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(Color.rtarrTertiaryText)
                            .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(group.events) { event in
                                ScheduleEventRow(event: event)
                                if event.id != group.events.last?.id {
                                    Rectangle()
                                        .fill(Color.rtarrSeparator)
                                        .frame(height: 1)
                                        .padding(.leading, 52)
                                }
                            }
                        }
                        .rtCard()
                    }
                }
                if !errorMessages.isEmpty {
                    Text(errorMessages.joined(separator: "\n"))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.rtarrFreshText)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

private struct ScheduleDayGroup: Identifiable {
    let day: Date
    let events: [ScheduleEvent]

    var id: Date { day }

    static func groups(_ events: [ScheduleEvent]) -> [ScheduleDayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: events) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted().map { day in
            ScheduleDayGroup(
                day: day,
                events: grouped[day, default: []].sorted { $0.date < $1.date }
            )
        }
    }

    static func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "TODAY" }
        if calendar.isDateInTomorrow(day) { return "TOMORROW" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased()
    }
}

private struct ScheduleEventRow: View {
    let event: ScheduleEvent

    var body: some View {
        switch event.kind {
        case .tvEpisode(let seriesTitle, let seasonNumber, let episodeNumber, let title, let hasFile):
            HStack(alignment: .top, spacing: 10) {
                ServiceIconTile(service: .sonarr, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(seriesTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                        .lineLimit(1)
                    Text("\(String(format: "S%02dE%02d", seasonNumber, episodeNumber)) · \(title)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(event.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.rtarrSecondaryText)
                    LibraryBadge(
                        text: hasFile ? "Downloaded" : "Upcoming",
                        style: hasFile ? .downloaded : .partial,
                        icon: hasFile ? "checkmark" : nil
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

        case .movieRelease(let title, let year, let releaseLabel):
            HStack(alignment: .top, spacing: 10) {
                ServiceIconTile(service: .radarr, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(year.map { "\(title) (\($0))" } ?? title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                        .lineLimit(1)
                    Text("Movie · \(releaseLabel) release")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                LibraryBadge(text: releaseLabel, style: .waiting, icon: nil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }
}

// MARK: - Shared prompt card

private struct ActivityPromptCard: View {
    var icon: String? = nil
    let title: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var isLoading: Bool = false

    var body: some View {
        VStack(spacing: 8) {
            if isLoading {
                ProgressView().tint(.rtarrAccent)
            } else if let icon {
                Image(systemName: icon)
                    .font(.system(size: 26))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(RTPrimaryButtonStyle())
                    .frame(maxWidth: 180)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .rtCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}
