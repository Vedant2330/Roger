import SwiftUI

/// Animated listening state view with live audio waveform metering and real-time transcript.
struct ListeningView: View {
    let transcript: String
    let audioLevel: Float
    let onSwitchToText: () -> Void
    let onSubmitTranscript: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()

            // Animated Mic Indicator + Live Waveform
            HStack(spacing: 8) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.blue)

                // 5-bar dynamic Float32 RMS audio waveform
                HStack(spacing: 3.5) {
                    ForEach(0..<5, id: \.self) { index in
                        let multiplier = Float(index % 2 == 0 ? 1.0 : 0.65)
                        let barHeight = max(5, CGFloat(audioLevel * multiplier * 24))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.blue.gradient)
                            .frame(width: 3.5, height: barHeight)
                            .animation(.easeOut(duration: 0.08), value: audioLevel)
                    }
                }
                .frame(height: 24)
            }

            // Live Transcript Display
            if transcript.isEmpty {
                Text("Listening… Say your request")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else {
                Text("\"\(transcript)\"")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 24)
            }

            Spacer()

            // Footer controls
            HStack {
                Button {
                    onSwitchToText()
                } label: {
                    Label("Type instead", systemImage: "keyboard")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                if !transcript.isEmpty {
                    Button {
                        onSubmitTranscript()
                    } label: {
                        Label("Done", systemImage: "arrow.up.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }
}
