import AVFoundation
import AVKit
import SwiftUI

/// Full-screen trailer player backed by `AVPlayer` (native HLS playback + system controls).
/// RT's trailer URL redirects to a clear HLS manifest, so no web view is needed.
struct TrailerPlayerView: View {
    let trailer: RTTrailer

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer

    init(trailer: RTTrailer) {
        self.trailer = trailer
        _player = State(initialValue: AVPlayer(url: trailer.playbackURL))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            VideoPlayer(player: player)
                .ignoresSafeArea()
                .accessibilityIdentifier("trailer-player")

            topBar
        }
        .onAppear {
            // Play through the silent switch, like any video player.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
        }
        .onDisappear {
            player.pause()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.black.opacity(0.55)))
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trailer-close")
            .accessibilityLabel("Close trailer")

            VStack(alignment: .leading, spacing: 1) {
                Text(trailer.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let duration = trailer.durationText {
                    Text(duration)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 4, x: 0, y: 1)

            Spacer(minLength: 0)
        }
        .padding(.leading, 14)
        .padding(.top, 10)
    }
}
