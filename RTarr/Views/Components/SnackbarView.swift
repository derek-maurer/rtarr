import SwiftUI

/// Dark confirmation bar floating above the tab bar: success (green check) or error (red, with action).
struct SnackbarView: View {
    let message: SnackbarMessage
    let onAction: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(message.style == .success ? Color.rtarrGreen : Color.rtarrAccent)
                Image(systemName: message.style == .success ? "checkmark" : "exclamationmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(message.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let detail = message.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let actionTitle = message.actionTitle {
                Button(actionTitle, action: onAction)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xFF8A75))
                    .buttonStyle(.plain)
                    .padding(.leading, 2)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.rtarrSnackbarBackground)
                .shadow(color: .black.opacity(0.3), radius: 18, x: 0, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}
