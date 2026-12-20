import AVFoundation
import SwiftUI
import Combine

/// Decode one local frame at a time. During fast drags, skip intermediate
/// requests and always finish on the newest position.
@MainActor
private final class Frames: ObservableObject {
    @Published var image: UIImage?
    private var generator: AVAssetImageGenerator?
    private var worker: Task<Void, Never>?
    private var pending: Double?
    private var generation = 0

    func request(_ time: Double, movie: Movie) {
        pending = min(time, max(0, movie.duration - 0.1))
        if generator == nil {
            let decoder = AVAssetImageGenerator(asset: AVURLAsset(url: movie.url))
            decoder.appliesPreferredTrackTransform = true
            decoder.maximumSize = CGSize(width: 384, height: 256)
            let tolerance = CMTime(seconds: 0.35, preferredTimescale: 600)
            decoder.requestedTimeToleranceBefore = tolerance
            decoder.requestedTimeToleranceAfter = tolerance
            generator = decoder
            image = UIImage(contentsOfFile: movie.poster.path)
        }
        guard let generator, worker == nil else { return }
        let token = generation
        worker = Task {
            while let target = pending, token == generation {
                pending = nil
                let time = CMTime(seconds: target, preferredTimescale: 600)
                let frame = try? await generator.image(at: time)
                guard token == generation else { return }
                if let frame { image = UIImage(cgImage: frame.image) }
                try? await Task.sleep(for: .milliseconds(65))
            }
            if token == generation { worker = nil }
        }
    }

    func stop() {
        generation += 1
        pending = nil
        worker?.cancel()
        generator?.cancelAllCGImageGeneration()
        generator = nil
        worker = nil
        image = nil
    }
}

struct Scrubber: View {
    let movie: Movie
    @Binding var seconds: Double
    @Binding var dragging: Bool
    let commit: (Double) -> Void
    @StateObject private var frames = Frames()

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fraction = min(1, max(0, seconds / movie.duration))
            let photoWidth = min(150, width * 0.54)
            let x = width * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.35)).frame(height: dragging ? 6 : 4)
                Capsule().fill(Color.drop).frame(width: x, height: dragging ? 6 : 4)
                Circle().fill(Color.drop).frame(width: dragging ? 21 : 14)
                    .offset(x: x - (dragging ? 10.5 : 7))
            }
            .frame(width: width, height: 44)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    dragging = true
                    seconds = movie.duration * max(0, min(1, value.location.x / width))
                    frames.request(seconds, movie: movie)
                }
                .onEnded { _ in
                    frames.stop()
                    commit(seconds)
                    dragging = false
                })
            .overlay(alignment: .bottomLeading) {
                if dragging {
                    VStack(spacing: 4) {
                        ZStack {
                            Color.black
                            if let photo = frames.image {
                                Image(uiImage: photo).resizable().scaledToFit()
                            } else { ProgressView().tint(.white) }
                        }
                        .frame(width: photoWidth, height: photoWidth * 9 / 16)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white, lineWidth: 1.5))
                        Text(clockTime(seconds)).font(.footnote.bold()).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 3).background(.black.opacity(0.85), in: Capsule())
                    }
                    .offset(x: previewCenter(width: width, imageWidth: photoWidth, fraction: fraction) - photoWidth / 2, y: -42)
                    .allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(clockTime(seconds))
            .accessibilityAdjustableAction { direction in
                commit(min(movie.duration, max(0, seconds + (direction == .increment ? 5 : -5))))
            }
        }.frame(height: 44)
        .onDisappear { frames.stop() }
    }
}
