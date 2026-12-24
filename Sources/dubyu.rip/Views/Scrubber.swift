import SwiftUI

// MARK: - Scrubber View

struct ScrubberView: View {
    @ObservedObject var player: AudioPlayerManager
    @State private var isDragging: Bool = false
    @State private var dragPosition: Double = 0.0

    var currentProgress: Double {
        if isDragging {
            return dragPosition
        }
        guard player.duration > 0 else { return 0 }
        return min(max(player.currentTime / player.duration, 0), 1)
    }

    var displayTime: Double {
        if isDragging {
            return dragPosition * player.duration
        }
        return player.currentTime
    }

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(height: 4)

                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(4, width * currentProgress), height: 4)

                    Circle()
                        .fill(Color.white)
                        .frame(width: isDragging ? 10 : 8, height: isDragging ? 10 : 8)
                        .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 1)
                        .offset(x: min(max(0, width * currentProgress - (isDragging ? 5 : 4)), max(0, width - (isDragging ? 10 : 8))))
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            player.isScrubbing = true
                            let progress = max(0, min(1, value.location.x / width))
                            dragPosition = progress
                        }
                        .onEnded { value in
                            let progress = max(0, min(1, value.location.x / width))
                            let targetTime = progress * player.duration
                            player.seek(to: targetTime)
                            isDragging = false
                            player.isScrubbing = false
                        }
                )
            }
            .frame(height: 14)

            Text("\(Formatting.clock(displayTime)) / \(Formatting.clock(player.duration))")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Formatting.clock(displayTime)) of \(Formatting.clock(player.duration))")
    }
}

// MARK: - Donut Progress View

struct DonutProgressView: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.accentColor.opacity(0.25), lineWidth: 2.5)

            Circle()
                .trim(from: 0, to: max(0.08, min(progress, 1.0)))
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.15), value: progress)
        }
        .frame(width: 14, height: 14)
    }
}
