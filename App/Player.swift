import SwiftUI
import Combine
import AVFoundation
import CoreMotion

private final class Picture: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}

private struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> Picture {
        let view = Picture()
        let layer = view.layer as! AVPlayerLayer
        layer.player = player
        layer.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: Picture, context: Context) {}
}

struct Player: View {
    @State var queue: Playback
    @EnvironmentObject var library: Library
    private var movie: Movie { queue.movies[queue.index] }
    private var hasNext: Bool { queue.index + 1 < queue.movies.count }
    private func save(_ time: Double) { library.edit(movie) { $0.position = time } }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var player = AVPlayer()
    @State private var showing = true
    @State private var lastTouch = Date.now
    @State private var seconds = 0.0
    @State private var saved = 0.0
    @State private var speed: Float = 1
    @State private var playing = true
    @State private var scrubbing = false
    @State private var feedback: Int?
    @State private var deadline: Date?
    @State private var remaining = 0
    @State private var timerFinished = false
    @State private var failure: String?
    @State private var motion = CMMotionManager()
    @State private var tilt = Tilt()
    @State private var manual: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pulse = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { safe in
            GeometryReader { screen in
                let size = screen.size
                let wide = size.width > size.height
                let turns = manual ?? (wide ? 0 : tilt.turns)
                let sideways = turns != 0
                canvas(turns: turns, nativeLandscape: wide, insets: padding(safe.safeAreaInsets, turns))
                    .frame(width: sideways ? size.height : size.width, height: sideways ? size.width : size.height)
                    .rotationEffect(.degrees(90 * Double(turns)))
                    .position(x: size.width / 2, y: size.height / 2)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: turns)
                    .onChange(of: wide) { _, _ in manual = nil }
            }.ignoresSafeArea()
        }
        .foregroundStyle(.white).tint(.white).preferredColorScheme(.dark)
        .statusBarHidden(!showing)
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            startTilt()
            player.replaceCurrentItem(with: AVPlayerItem(url: movie.url))
            seconds = movie.position
            if seconds > 0 { seek(seconds) }
            play()
        }
        .onReceive(pulse) { tick($0) }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            if let item = note.object as? AVPlayerItem, item === player.currentItem {
                pause()
                seconds = movie.duration
                save(0)
                if hasNext && !timerFinished && (deadline ?? .distantFuture) > .now {
                    switchTrack(to: queue.index + 1)
                }
            }
        }
        .onChange(of: phase) { _, new in
            if new == .active { startTilt() } else { motion.stopAccelerometerUpdates() }
            if new == .background { pause(); checkpoint() }
        }
        .onDisappear {
            motion.stopAccelerometerUpdates()
            pause()
            checkpoint()
            player.replaceCurrentItem(with: nil)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        .alert("Playback unavailable", isPresented: Binding(get: { failure != nil }, set: { _ in failure = nil })) {
            Button("Close") { dismiss() }
        } message: { Text(failure ?? "") }
    }

    private func padding(_ edges: EdgeInsets, _ turns: Int) -> EdgeInsets {
        guard turns != 0 else { return edges }
        return EdgeInsets(top: turns > 0 ? edges.trailing : edges.leading,
                          leading: turns > 0 ? edges.top : edges.bottom,
                          bottom: turns > 0 ? edges.leading : edges.trailing,
                          trailing: turns > 0 ? edges.bottom : edges.top)
    }

    private func canvas(turns: Int, nativeLandscape: Bool, insets: EdgeInsets) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: player).ignoresSafeArea().allowsHitTesting(false)
            if showing { Color.black.opacity(0.42).ignoresSafeArea().allowsHitTesting(false) }
            HStack(spacing: 0) {
                zone(-5)
                zone(5)
            }.ignoresSafeArea()
            if showing {
                controls(turns: turns, nativeLandscape: nativeLandscape).padding(insets).transition(.opacity)
            }
            if let feedback {
                HStack {
                    if feedback > 0 { Spacer() }
                    Label("5 sec", systemImage: feedback < 0 ? "gobackward.5" : "goforward.5")
                        .font(.headline).padding().background(.black.opacity(0.7), in: Capsule())
                    if feedback < 0 { Spacer() }
                }.padding(.horizontal, 30).allowsHitTesting(false)
            }
        }
    }

    private func startTilt() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.15
        motion.startAccelerometerUpdates()
    }

    private func zone(_ delta: Int) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) {
                lastTouch = .now
                feedback = delta
                seek(seconds + Double(delta))
            }
            .onTapGesture {
                lastTouch = .now
                withAnimation(.easeOut(duration: 0.15)) { showing.toggle() }
            }
            .accessibilityLabel(delta < 0 ? "Back five seconds" : "Forward five seconds")
            .accessibilityAction { seek(seconds + Double(delta)) }
    }

    private func controls(turns: Int, nativeLandscape: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Button { dismiss() } label: { Image(systemName: "chevron.down").frame(width: 36, height: 44) }
                    .accessibilityLabel("Close player")
                Text(movie.title).font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { rate in
                        Button {
                            speed = rate
                            lastTouch = .now
                            if playing { player.rate = speed }
                        } label: {
                            Label(String(format: "%g×", rate), systemImage: speed == rate ? "checkmark" : "speedometer")
                        }
                    }
                } label: { Text(String(format: "%g×", speed)).bold().frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Playback speed")
                Menu {
                    ForEach([5, 10, 15, 20, 30, 45, 60, 90], id: \.self) { minutes in
                        Button("\(minutes) minutes") {
                            remaining = minutes * 60
                            deadline = Date.now.addingTimeInterval(Double(remaining))
                            timerFinished = false
                            lastTouch = .now
                        }
                    }
                    if deadline != nil { Button("Turn off", role: .destructive) { deadline = nil } }
                } label: {
                    Image(systemName: deadline == nil ? "moon" : "moon.fill").frame(width: 38, height: 44)
                }.accessibilityLabel("Sleep timer")
            }
            Spacer()
            HStack(spacing: 30) {
                if queue.movies.count > 1 {
                    Button { switchTrack(to: queue.index - 1) } label: {
                        Image(systemName: "backward.end.fill").font(.title2).frame(width: 44, height: 44)
                    }.disabled(queue.index == 0).opacity(queue.index == 0 ? 0.35 : 1).accessibilityLabel("Previous video")
                }
                Button { playing ? pause() : play() } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 32))
                    .frame(width: 72, height: 72).background(.black.opacity(0.55), in: Circle())
            }.accessibilityLabel(playing ? "Pause" : "Play")
                if queue.movies.count > 1 {
                    Button { switchTrack(to: queue.index + 1) } label: {
                        Image(systemName: "forward.end.fill").font(.title2).frame(width: 44, height: 44)
                    }.disabled(!hasNext).opacity(hasNext ? 1 : 0.35).accessibilityLabel("Next video")
                }
            }.opacity(scrubbing ? 0 : 1)
            Spacer()
            HStack {
                Text("\(clockTime(seconds)) / \(clockTime(movie.duration))")
                Spacer()
                if deadline != nil { Label(clockTime(Double(remaining)), systemImage: "moon.fill") }
                if timerFinished { Text("Sleep timer ended") }
                if manual != nil {
                    Button("Auto") { manual = nil; lastTouch = .now }
                        .accessibilityLabel("Follow phone rotation")
                }
                Button {
                    lastTouch = .now
                    manual = turns == 0 ? (nativeLandscape ? -1 : (tilt.turns == -1 ? -1 : 1)) : 0
                } label: {
                    Image(systemName: "rotate.right").font(.title3).frame(width: 42, height: 36)
                }.accessibilityLabel("Rotate player")
            }.font(.footnote.bold()).monospacedDigit().opacity(scrubbing ? 0 : 1)
            Scrubber(movie: movie, seconds: $seconds, dragging: $scrubbing) { target in
                lastTouch = .now
                seek(target)
            }.id(movie.id)
        }.padding(.horizontal, 18).padding(.vertical, 10)
    }

    private func switchTrack(to index: Int) {
        guard queue.movies.indices.contains(index) else { return }
        checkpoint()
        queue.index = index
        scrubbing = false
        seconds = 0
        saved = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: movie.url))
        play()
    }

    private func seek(_ time: Double) {
        seconds = min(movie.duration, max(0, time))
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    private func play() {
        if seconds >= movie.duration - 0.1 { seek(0) }
        playing = true
        timerFinished = false
        lastTouch = .now
        player.playImmediately(atRate: speed)
        UIApplication.shared.isIdleTimerDisabled = true
    }
    private func pause() {
        player.pause()
        playing = false
        showing = true
        UIApplication.shared.isIdleTimerDisabled = false
    }
    private func checkpoint() {
        saved = seconds
        save(seconds >= movie.duration - 2 ? 0 : seconds)
    }
    private func tick(_ now: Date) {
        if !scrubbing, let gravity = motion.accelerometerData?.acceleration {
            tilt.sample(x: gravity.x, y: gravity.y)
        }
        if let deadline {
            remaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
            if remaining == 0 {
                self.deadline = nil
                timerFinished = true
                pause()
            }
        }
        if player.currentItem?.status == .failed, failure == nil {
            pause()
            failure = player.currentItem?.error?.localizedDescription ?? "This video could not be opened."
        }
        if !scrubbing {
            let time = player.currentTime().seconds
            if time.isFinite && player.currentItem?.status == .readyToPlay {
                seconds = min(movie.duration, max(0, time))
                if abs(seconds - saved) >= 10 { checkpoint() }
            }
        }
        if feedback != nil && now.timeIntervalSince(lastTouch) > 0.55 { feedback = nil }
        if showing && playing && !scrubbing && now.timeIntervalSince(lastTouch) > 3.5 {
            withAnimation(.easeOut(duration: 0.2)) { showing = false }
        }
    }
}
