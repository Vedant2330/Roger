import SwiftUI

/// Compact activity indicator displayed while Hermes processes a request, with single Stop control.
struct ThinkingView: View {
    let onStopWork: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()

            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.regular)

            Text("Hermes is thinking…")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)

            Button(role: .destructive) {
                onStopWork()
            } label: {
                Label("Stop Work", systemImage: "stop.fill")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(.red)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
