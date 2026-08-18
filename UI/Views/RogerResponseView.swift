import SwiftUI

/// Display view for complete Hermes responses with clean action bar (Read Aloud, Copy, Ask Again).
struct RogerResponseView: View {
    let responseText: String
    let onSpeak: () -> Void
    let onNewRequest: () -> Void

    @State private var isCopied = false

    var body: some View {
        VStack(spacing: 0) {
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
