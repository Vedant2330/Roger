import SwiftUI

/// Animated TTS speaking view indicating active voice readout with a single Stop control.
struct SpeakingView: View {
    let responseText: String
    let speakingText: String
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            // Header Indicator & Output Audio Visualizer
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.3.fill")
                    .font(.subheadline)
                    .foregroundStyle(.blue)

                Text("Speaking…")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.blue)

                Spacer()

                Button(role: .destructive, action: onStop) {
                    Label("Stop Speaking", systemImage: "stop.fill")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Scrollable Response Readout
            ScrollView {
                Text(responseText)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
            }

            Spacer(minLength: 4)
        }
    }
}
