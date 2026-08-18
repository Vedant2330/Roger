import SwiftUI

/// Refined activity state card displayed while Hermes processes a request, with a single Stop control.
struct ThinkingView: View {
    let onStopWork: () -> Void

    @State private var phase = 0

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 4)

            // Pulsing Orb Activity Indicator
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.blue.gradient)
                        .frame(width: 7, height: 7)
                        .scaleEffect(phase == index ? 1.3 : 0.85)
                        .opacity(phase == index ? 1.0 : 0.4)
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
                    phase = (phase + 1) % 3
                }
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 5, height: 5)
                Text("Hermes is thinking…")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.04)))

            Button(role: .destructive) {
                onStopWork()
            } label: {
                Label("Stop Work", systemImage: "stop.fill")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
