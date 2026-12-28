import SwiftUI

/// iOS-style segmented control styled like the Direction B mockup (white sliding pill on a grey track).
struct RTSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    guard selection != option else { return }
                    withAnimation(.snappy(duration: 0.22)) {
                        selection = option
                    }
                } label: {
                    Text(title(option))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.rtarrInk : Color.rtarrSegmentLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.rtarrSegmentSelected)
                                    .shadow(color: .black.opacity(0.13), radius: 2, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "segment-selection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.rtarrSegmentTrack)
        )
    }
}
