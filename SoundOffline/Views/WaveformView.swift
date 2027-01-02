import SwiftUI
import UIKit

/// Single authentic SoundCloud iOS mirrored gliding waveform scrubber (no second slider!)
struct WaveformView: View {
    let samples: [Float]
    let currentTime: TimeInterval
    let duration: TimeInterval
    let onSeek: (Double) -> Void

    @State private var isScrubbing = false
    @State private var dragStartProgress: Double = 0
    @State private var scrubProgress: Double = 0
    @State private var lastHapticBucket: Int = -1

    private var liveProgress: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, currentTime / duration))
    }

    private var displayedProgress: Double {
        isScrubbing ? scrubProgress : liveProgress
    }

    private var displayedTime: TimeInterval {
        displayedProgress * max(0, duration)
    }

    var body: some View {
        GeometryReader { geo in
            let viewWidth = max(1, geo.size.width)
            let viewHeight = max(1, geo.size.height)
            let midX = viewWidth / 2
            let trackCanvasWidth = viewWidth * 1.25
            let barCount = max(1, samples.count)
            let step = trackCanvasWidth / CGFloat(barCount)
            let barWidth = max(2.0, step * 0.62)
            let startX = midX - CGFloat(displayedProgress) * trackCanvasWidth

            ZStack {
                Canvas { context, size in
                    let splitY = size.height * 0.66
                    let upperMaxH = splitY - 4
                    let lowerMaxH = size.height - splitY - 4

                    for i in 0..<barCount {
                        let x = startX + CGFloat(i) * step
                        if x + barWidth < -4 || x > size.width + 4 { continue }

                        let amp = CGFloat(max(0.12, min(1.0, samples[i])))
                        let upperH = max(4, amp * upperMaxH)
                        let lowerH = max(2.5, amp * lowerMaxH * 0.85)
                        let barCenter = x + barWidth / 2
                        let isPlayed = barCenter <= midX

                        let upperRect = CGRect(
                            x: x,
                            y: splitY - upperH - 1,
                            width: barWidth,
                            height: upperH
                        )
                        let lowerRect = CGRect(
                            x: x,
                            y: splitY + 1.5,
                            width: barWidth,
                            height: lowerH
                        )

                        let upperColor: Color = isPlayed ? SCTheme.orange : SCTheme.waveformUnplayedUpper
                        let lowerColor: Color = isPlayed ? SCTheme.orange.opacity(0.45) : SCTheme.waveformUnplayedLower

                        context.fill(
                            Path(roundedRect: upperRect, cornerRadius: barWidth / 2),
                            with: .color(upperColor)
                        )
                        context.fill(
                            Path(roundedRect: lowerRect, cornerRadius: barWidth / 2),
                            with: .color(lowerColor)
                        )
                    }

                    let baseline = CGRect(x: 0, y: splitY - 0.25, width: size.width, height: 0.5)
                    context.fill(Path(baseline), with: .color(Color.white.opacity(0.18)))
                }

                // Center fixed vertical playhead needle
                Rectangle()
                    .fill(isScrubbing ? SCTheme.orange : Color.white)
                    .frame(width: isScrubbing ? 2.5 : 1.5, height: viewHeight + 6)
                    .shadow(color: .black.opacity(0.6), radius: 3)

                // SoundCloud Black Timecode Pill anchored on the playhead
                HStack(spacing: 5) {
                    Text(Duration.formatSeconds(displayedTime))
                        .foregroundColor(isScrubbing ? SCTheme.orange : .white)
                        .fontWeight(.bold)

                    Text("|")
                        .foregroundColor(Color.white.opacity(0.35))

                    Text(Duration.formatSeconds(duration))
                        .foregroundColor(Color(white: 0.72))
                }
                .font(.system(size: isScrubbing ? 12.5 : 11.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.88))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(isScrubbing ? SCTheme.orange.opacity(0.8) : Color.white.opacity(0.14), lineWidth: 0.8)
                )
                .cornerRadius(4)
                .offset(y: viewHeight * 0.16)
                .scaleEffect(isScrubbing ? 1.08 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isScrubbing)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.translation.width
                        if !isScrubbing {
                            isScrubbing = true
                            dragStartProgress = liveProgress
                            scrubProgress = liveProgress
                            lastHapticBucket = Int(liveProgress * 40)
                        }
                        if abs(dx) > 2 {
                            let delta = -Double(dx / trackCanvasWidth)
                            let updated = max(0, min(1, dragStartProgress + delta))
                            scrubProgress = updated
                            triggerHapticIfNeeded(for: updated)
                        }
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let finalProgress: Double
                        if abs(dx) <= 3 {
                            let tapDelta = Double((value.startLocation.x - midX) / trackCanvasWidth)
                            finalProgress = max(0, min(1, dragStartProgress + tapDelta))
                        } else {
                            let delta = -Double(dx / trackCanvasWidth)
                            finalProgress = max(0, min(1, dragStartProgress + delta))
                        }
                        scrubProgress = finalProgress
                        onSeek(finalProgress)
                        isScrubbing = false
                    }
            )
        }
        .frame(height: 92)
    }

    private func triggerHapticIfNeeded(for progress: Double) {
        let bucket = Int(progress * 40)
        if bucket != lastHapticBucket {
            lastHapticBucket = bucket
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.45)
        }
    }
}
