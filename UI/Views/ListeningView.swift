import SwiftUI

/// Signature voice interaction surface for Roger with RMS-reactive mic badge, compact audio signal, and live transcript command.
struct ListeningView: View {
    let transcript: String
    let audioLevel: Float
    let onSwitchToText: () -> Void
    let onSubmitTranscript: () -> Void

    var body: some View {
        let level = CGFloat(min(max(audioLevel, 0.0), 1.0))

        VStack(spacing: 8) {
            Spacer(minLength: 2)

            // Signature Central Mic System (RMS-Reactive Badge + Signal + Status)
            VStack(spacing: 6) {
                // 1. RMS-reactive Microphone Ring
                ZStack {
                    Circle()
                        .stroke(Color.blue.opacity(0.18 + Double(level * 0.28)), lineWidth: 1.5)
                        .frame(width: 44, height: 44)
                        .scaleEffect(1.0 + (level * 0.14))

                    Circle()
                        .fill(Color.blue.opacity(0.10 + Double(level * 0.12)))
                        .frame(width: 38, height: 38)
                        .scaleEffect(1.0 + (level * 0.05))

                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.blue)
                        .scaleEffect(1.0 + (level * 0.04))
                }
                .animation(.easeOut(duration: 0.08), value: audioLevel)

                // 2. Compact Audio Signal Visualization
                AudioLevelIndicator(audioLevel: audioLevel, barCount: 7)

                // 3. Listening State Pill Badge
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 5, height: 5)
                    Text("Listening")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.blue)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.blue.opacity(0.1)))
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Roger listening")

            Spacer(minLength: 2)

            // 4. Live Voice Command / Transcript Display
            VStack {
                if transcript.isEmpty {
                    Text("Say something...")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                } else {
                    Text(transcript)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 12)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.horizontal, 16)
            .animation(.easeInOut(duration: 0.15), value: transcript)

            Spacer(minLength: 2)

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
                .accessibilityLabel("Type instead")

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
                    .accessibilityLabel("Done")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }
}
