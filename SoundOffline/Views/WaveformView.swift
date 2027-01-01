import SwiftUI
import UIKit

/// Authentic SoundCloud iOS mirrored gliding waveform + instant full-track scrubber
struct WaveformView: View {
    let samples: [Float]
    let currentTime: TimeInterval
    let duration: TimeInterval
    let onSeek: (Double) -> Void

    @State private var isScrubbingWaveform = false
    @State private var dragStartProgress: Double = 0
    @State private var scrubProgress: Double = 0
    @State private var isScrubbingSlider = false
    @State private var lastHapticBucket: Int = -1

    private var liveProgress: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, currentTime / duration))
    }

    private var displayedProgress: Double {
        if isScrubbingWaveform || isScrubbingSlider {
            return scrubProgress
        }
        return liveProgress
    }

    private var displayedTime: TimeInterval {
        displayedProgress * max(0, duration)
    }

    private var isActivelyScrubbing: Bool {
        isScrubbingWaveform || isScrubbingSlider
    }

    var body: some View {
        VStack(spacing: 14) {
            // 1. SoundCloud Signature Gliding Mirrored Waveform with Center Playhead
            GeometryReader { geo in
                let viewWidth = max(1, geo.size.width)
                let viewHeight = max(1, geo.size.height)
                let midX = viewWidth / 2
                // Waveform spans 1.45x screen width so it glides smoothly under the center needle
                // while still allowing a single thumb swipe to traverse almost the entire track.
                let trackCanvasWidth = viewWidth * 1.45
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

                            let upperColor: Color = isPlayed ? SCTheme.orange : Color.white.opacity(0.90)
                            let lowerColor: Color = isPlayed ? SCTheme.orange.opacity(0.45) : Color.white.opacity(0.32)

                            context.fill(
                                Path(roundedRect: upperRect, cornerRadius: barWidth / 2),
                                with: .color(upperColor)
                            )
                            context.fill(
                                Path(roundedRect: lowerRect, cornerRadius: barWidth / 2),
                                with: .color(lowerColor)
                            )
                        }

                        // Subtle horizontal baseline divider
                        let baseline = CGRect(x: 0, y: splitY - 0.25, width: size.width, height: 0.5)
                        context.fill(Path(baseline), with: .color(Color.white.opacity(0.18)))
                    }

                    // Center fixed vertical playhead needle
                    Rectangle()
                        .fill(isActivelyScrubbing ? SCTheme.orange : Color.white)
                        .frame(width: isActivelyScrubbing ? 2.5 : 1.5, height: viewHeight + 6)
                        .shadow(color: .black.opacity(0.6), radius: 3)

                    // SoundCloud Black Timecode Pill anchored on the playhead
                    HStack(spacing: 5) {
                        Text(Duration.formatSeconds(displayedTime))
                            .foregroundColor(isActivelyScrubbing ? SCTheme.orange : .white)
                            .fontWeight(.bold)

                        Text("|")
                            .foregroundColor(Color.white.opacity(0.35))

                        Text(Duration.formatSeconds(duration))
                            .foregroundColor(Color(white: 0.72))
                    }
                    .font(.system(size: isActivelyScrubbing ? 12.5 : 11.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.88))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(isActivelyScrubbing ? SCTheme.orange.opacity(0.8) : Color.white.opacity(0.14), lineWidth: 0.8)
                    )
                    .cornerRadius(4)
                    .offset(y: viewHeight * 0.16)
                    .scaleEffect(isActivelyScrubbing ? 1.08 : 1.0)
                    .animation(.easeOut(duration: 0.12), value: isActivelyScrubbing)
                }
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let dx = value.translation.width
                            if !isScrubbingWaveform {
                                isScrubbingWaveform = true
                                dragStartProgress = liveProgress
                                scrubProgress = liveProgress
                                lastHapticBucket = Int(liveProgress * 40)
                            }
                            if abs(dx) > 2 {
                                // Pulling waveform left advances forward; pulling right rewinds (1:1 finger tracking)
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
                                // Simple tap on a bar left/right of center playhead -> jump that exact point to center!
                                let tapDelta = Double((value.startLocation.x - midX) / trackCanvasWidth)
                                finalProgress = max(0, min(1, dragStartProgress + tapDelta))
                            } else {
                                let delta = -Double(dx / trackCanvasWidth)
                                finalProgress = max(0, min(1, dragStartProgress + delta))
                            }
                            scrubProgress = finalProgress
                            onSeek(finalProgress)
                            isScrubbingWaveform = false
                        }
                )
            }
            .frame(height: 86)

            // 2. Precision Full-Track Quick-Seek Bar (for instant 1-tap or left-to-right jumps anywhere)
            GeometryReader { barGeo in
                let w = max(1, barGeo.size.width)
                let thumbX = w * CGFloat(displayedProgress)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 4)

                    Capsule()
                        .fill(SCTheme.orange)
                        .frame(width: max(0, thumbX), height: 4)

                    Circle()
                        .fill(Color.white)
                        .frame(width: isScrubbingSlider ? 16 : 11, height: isScrubbingSlider ? 16 : 11)
                        .overlay(Circle().stroke(SCTheme.orange, lineWidth: 2))
                        .shadow(color: .black.opacity(0.45), radius: 3)
                        .offset(x: max(0, min(w - 11, thumbX - (isScrubbingSlider ? 8 : 5.5))))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            isScrubbingSlider = true
                            let p = max(0, min(1, Double(val.location.x / w)))
                            scrubProgress = p
                            triggerHapticIfNeeded(for: p)
                        }
                        .onEnded { val in
                            let p = max(0, min(1, Double(val.location.x / w)))
                            scrubProgress = p
                            onSeek(p)
                            isScrubbingSlider = false
                        }
                )
            }
            .frame(height: 22)
        }
    }

    private func triggerHapticIfNeeded(for progress: Double) {
        let bucket = Int(progress * 40)
        if bucket != lastHapticBucket {
            lastHapticBucket = bucket
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.45)
        }
    }
}
