import SwiftUI

/// Compact audio signal visualization driven purely by real Float32 RMS audio level metering.
struct AudioLevelIndicator: View {
    let audioLevel: Float
    let barCount: Int

    private let multipliers: [CGFloat] = [0.35, 0.65, 1.0, 0.7, 0.9, 0.55, 0.4]

    init(audioLevel: Float, barCount: Int = 7) {
        self.audioLevel = audioLevel
        self.barCount = barCount
    }

    var body: some View {
        let normalized = CGFloat(min(max(audioLevel, 0.0), 1.0))

        HStack(spacing: 3) {
            ForEach(0..<min(barCount, multipliers.count), id: \.self) { index in
                let mult = multipliers[index]
                let height = max(3.5, 3.5 + (normalized * mult * 16.0))
                let opacity = Double(0.4 + (normalized * mult * 0.55))

                RoundedRectangle(cornerRadius: 1.75, style: .continuous)
                    .fill(Color.blue.opacity(opacity))
                    .frame(width: 3, height: height)
            }
        }
        .frame(height: 20)
        .animation(.easeOut(duration: 0.08), value: audioLevel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone input level")
        .accessibilityValue("\(Int(normalized * 100)) percent")
    }
}
