import AVFoundation
import SwiftUI
import Observation

/// Um único player de vídeo, compartilhado pelo iPad e pela TV.
/// Os dois mostram a MESMA reprodução (mesma imagem, mesmo tempo, um só som).
@MainActor @Observable
final class VideoController {
    static let shared = VideoController()

    let player = AVPlayer()

    @ObservationIgnored private var loops = false
    @ObservationIgnored private var endObserver: NSObjectProtocol?

    private init() {
        // Evita que o AirPlay "roube" o vídeo e mostre a tela errada.
        player.allowsExternalPlayback = false
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemEnded() }
        }
    }

    // MARK: Estado (lido pelos controles, que atualizam várias vezes por segundo)

    var isPlayingNow: Bool { player.rate > 0 }

    var seconds: Double {
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    var durationSeconds: Double {
        let d = player.currentItem?.duration.seconds ?? 0
        return d.isFinite ? max(0, d) : 0
    }

    var fraction: Double {
        durationSeconds > 0 ? min(1, seconds / durationSeconds) : 0
    }

    // MARK: Controle

    /// Chamado sempre que a mídia "no ar" muda.
    func prepare(_ slide: Slide?) {
        guard let slide, let file = slide.videoFile else {
            player.pause()
            player.replaceCurrentItem(with: nil)
            return
        }
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: Media.url(file)))
        player.isMuted = slide.videoMuted ?? false
        loops = slide.videoLoop ?? false
        if slide.videoAutoplay ?? false { play() }
    }

    func play() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        player.play()
    }

    func pause() {
        player.pause()
    }

    func toggle() {
        if isPlayingNow {
            pause()
        } else {
            if durationSeconds > 0, seconds >= durationSeconds - 0.2 {
                player.seek(to: .zero)
            }
            play()
        }
    }

    func restart() {
        player.seek(to: .zero)
        play()
    }

    func seek(fraction: Double) {
        let target = CMTime(seconds: fraction * durationSeconds, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func itemEnded() {
        if loops {
            player.seek(to: .zero)
            player.play()
        }
    }
}

// MARK: - Camada de vídeo (usada no iPad e na TV)

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct VideoPlayerView: UIViewRepresentable {
    let player: AVPlayer
    var fill = false

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }
}

// MARK: - Controles do vídeo (só no iPad, sobre o slide "NA TELA")

struct VideoControls: View {
    @State private var scrub: Double?

    var body: some View {
        let vc = VideoController.shared
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            HStack(spacing: 10) {
                Button { vc.toggle() } label: {
                    Image(systemName: vc.isPlayingNow ? "pause.fill" : "play.fill")
                        .frame(width: 26, height: 22)
                }
                Button { vc.restart() } label: {
                    Image(systemName: "gobackward")
                        .frame(width: 26, height: 22)
                }
                Slider(
                    value: Binding(
                        get: { scrub ?? vc.fraction },
                        set: { scrub = $0 }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let s = scrub {
                            vc.seek(fraction: s)
                            scrub = nil
                        }
                    }
                )
                Text("\(Self.format(vc.seconds)) / \(Self.format(vc.durationSeconds))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(8)
            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private static func format(_ t: Double) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
