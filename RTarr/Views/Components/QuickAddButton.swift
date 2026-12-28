import SwiftUI

/// Circular quick-add control from the list rows: plus → spinning ring → green check.
struct QuickAddButton: View {
    let state: RowAddState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                switch state {
                case .idle:
                    Circle().fill(Color.rtarrControlFill)
                    Circle().stroke(Color.rtarrControlStroke, lineWidth: 1.5)
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                case .adding:
                    AddingRing()
                case .added:
                    Circle().fill(Color.rtarrGreen)
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(state != .idle)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        switch state {
        case .idle: return "Add"
        case .adding: return "Adding"
        case .added: return "Added"
        }
    }
}

private struct AddingRing: View {
    @State private var isSpinning = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.rtarrSegmentTrack, lineWidth: 3)
            Circle()
                .trim(from: 0, to: 0.55)
                .stroke(Color.rtarrAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
        }
        .padding(1.5)
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                isSpinning = true
            }
        }
    }
}
