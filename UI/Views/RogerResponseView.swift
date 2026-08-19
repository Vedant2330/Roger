import Foundation
import SwiftUI

/// Display view for complete Hermes responses and confirmation prompts with action bar.
struct RogerResponseView: View {
    let responseText: String
    let warningDescription: String?
    let onSpeak: () -> Void
    let onNewRequest: () -> Void
    let onConfirmAction: ((Bool) -> Void)?

    @State private var isCopied = false

    init(
        responseText: String,
        warningDescription: String? = nil,
        onSpeak: @escaping () -> Void,
        onNewRequest: @escaping () -> Void,
        onConfirmAction: ((Bool) -> Void)? = nil
    ) {
        self.responseText = responseText
        self.warningDescription = warningDescription
        self.onSpeak = onSpeak
        self.onNewRequest = onNewRequest
        self.onConfirmAction = onConfirmAction
    }

    var body: some View {
        VStack(spacing: 0) {
            if let warningDescription {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(warningDescription)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.orange)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.orange.opacity(0.12)))
                .padding(.top, 10)
            }

            ScrollView {
                Text(responseText)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(16)
            }

            Divider()

            HStack {
                if let onConfirmAction {
                    Button(role: .destructive) {
                        onConfirmAction(false)
                    } label: {
                        Label("Cancel", systemImage: "xmark.circle")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)

                    Spacer()

                    Button {
                        onConfirmAction(true)
                    } label: {
                        Label("Allow", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                } else {
                    Button {
                        onSpeak()
                    } label: {
                        Label("Read Aloud", systemImage: "speaker.wave.2")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)

                    Spacer()

                    Button {
                        copyToClipboard(responseText)
                    } label: {
                        Label(isCopied ? "Copied!" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)

                    Button {
                        onNewRequest()
                    } label: {
                        Label("Ask Again", systemImage: "arrow.counterclockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            isCopied = false
        }
    }
}
