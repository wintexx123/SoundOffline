import SwiftUI

struct WaveformView: View {
    let samples: [Float]
    let progress: Double
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragProgress: Double = 0

    private var activeProgress: Double {
        isDragging ? dragProgress : progress
    }

    var body: some View {
        GeometryReader { geo in
            let count = max(1, samples.count)
            let totalWidth = geo.size.width
            let spacing: CGFloat = 2
            let barWidth = max(2, (totalWidth - CGFloat(count - 1) * spacing) / CGFloat(count))
            let maxHeight = geo.size.height

            HStack(alignment: .center, spacing: spacing) {
                ForEach(0..<count, id: \.self) { index in
                    let barProgress = Double(index) / Double(count)
                    let isPlayed = barProgress <= activeProgress
                    let amplitude = CGFloat(samples[index])
                    let barHeight = max(6, amplitude * maxHeight)

                    RoundedRectangle(cornerRadius: barWidth / 2)
                        .fill(isPlayed ? SCTheme.orange : Color.white.opacity(0.32))
                        .frame(width: barWidth, height: barHeight)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let p = max(0, min(1, value.location.x / max(1, totalWidth)))
                        dragProgress = p
                    }
                    .onEnded { value in
                        let p = max(0, min(1, value.location.x / max(1, totalWidth)))
                        isDragging = false
                        onSeek(p)
                    }
            )
        }
    }
}
