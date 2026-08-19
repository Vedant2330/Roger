import SwiftUI
import RogerCore

/// Refined 60fps working presence view displaying truthful elapsed duration and request preview.
struct ThinkingView: View {
    let snapshot: TaskSnapshot?
    let onStopWork: () -> Void

    @State private var pulse = false
    @State private var rotation: Double = 0

    init(snapshot: TaskSnapshot? = nil, onStopWork: @escaping () -> Void) {
        self.snapshot = snapshot
        self.onStopWork = onStopWork
    }

    var body: some View {
        let requestText = snapshot?.originalRequest ?? ""
        let startTime = snapshot?.startedAt ?? Date()

        VStack(spacing: 5) {
            Spacer(minLength: 4)

            // Signature Animated Working Presence Core (Compact Orb + Light Ring)
            ZStack {
                // Soft ambient glow
                Circle()
                    .fill(Color.blue.opacity(0.14))
                    .frame(width: 28, height: 28)
                    .scaleEffect(pulse ? 1.10 : 0.94)

                // Rotating gradient light ring
                Circle()
                    .stroke(
                        AngularGradient(
                            colors: [Color.blue, Color.cyan, Color.blue.opacity(0.2)],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        lineWidth: 1.75
                    )
                    .frame(width: 24, height: 24)
                    .rotationEffect(.degrees(rotation))

                // Inner specular core
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white, Color.blue],
                            center: .center,
                            startRadius: 0,
                            endRadius: 8
                        )
                    )
                    .frame(width: 10, height: 10)
                    .scaleEffect(pulse ? 1.06 : 0.94)
            }
            .frame(width: 32, height: 32)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                    pulse = true
                }
                withAnimation(.linear(duration: 4.0).repeatForever(autoreverses: false)) {
                    rotation = 360
                }
            }

            // Status Title & Live Elapsed Duration Timer
            let statusTitle: String = {
                if let state = snapshot?.state {
                    switch state {
                    case .working: return "Working on it…"
                    case .waitingForConfirmation, .waitingForClarification, .waitingForPermission: return "Waiting for confirmation…"
                    default: return "Thinking…"
                    }
                }
                return "Thinking…"
            }()

            HStack(spacing: 6) {
                Text(statusTitle)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                    let elapsed = Int(max(0, timeline.date.timeIntervalSince(startTime)))
                    let mins = elapsed / 60
                    let secs = elapsed % 60
                    Text(String(format: "%02d:%02d", mins, secs))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
            }

            // User Prompt Preview (Truncated to 1 line, bounded width)
            if !requestText.isEmpty {
                Text("\"\(requestText)\"")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 20)
            }

            Spacer(minLength: 4)

            // Stop Control (Native button, red tint, fully inset)
            Button(role: .destructive, action: onStopWork) {
                Label("Stop Work", systemImage: "stop.fill")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)
            .accessibilityLabel("Stop Work")

            Spacer(minLength: 6)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
