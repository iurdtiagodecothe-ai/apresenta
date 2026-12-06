import AVFoundation
import Observation

private final class PlayerDelegate: NSObject, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.onFinish?() }
    }
}

/// Toca a playlist de fundo. É independente dos slides:
/// trocar de imagem nunca interrompe a música.
@MainActor @Observable
final class AudioEngine {
    static let shared = AudioEngine()

    var tracks: [Track] = []
    var currentIndex: Int?
    var isPlaying = false
    var volume: Float = 0.8
    var loopPlaylist = true
    /// Repete a mesma música (ou áudio) sem parar, até você desligar.
    var repeatOne = false

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let delegate = PlayerDelegate()
    @ObservationIgnored private var fadeTask: Task<Void, Never>?

    private init() {
        delegate.onFinish = { [weak self] in
            Task { @MainActor in self?.trackFinished() }
        }
    }

    var currentTrack: Track? {
        guard let i = currentIndex, tracks.indices.contains(i) else { return nil }
        return tracks[i]
    }

    /// 0...1 (lido pela TimelineView, que atualiza a cada meio segundo)
    var progress: Double {
        guard let p = player, p.duration > 0 else { return 0 }
        return p.currentTime / p.duration
    }

    // MARK: Controle

    func load(_ newTracks: [Track]) {
        stop()
        tracks = newTracks
        currentIndex = nil
    }

    func play(index: Int) {
        guard tracks.indices.contains(index) else { return }
        fadeTask?.cancel()
        configureSession()
        do {
            let p = try AVAudioPlayer(contentsOf: Media.url(tracks[index].file))
            p.delegate = delegate
            p.volume = volume
            p.numberOfLoops = repeatOne ? -1 : 0
            p.prepareToPlay()
            p.play()
            player = p
            currentIndex = index
            isPlaying = true
        } catch {
            print("Erro ao tocar: \(error)")
        }
    }

    func togglePlay() {
        if let p = player {
            if p.isPlaying {
                p.pause()
                isPlaying = false
            } else {
                fadeTask?.cancel()
                p.volume = volume
                p.play()
                isPlaying = true
            }
        } else if !tracks.isEmpty {
            play(index: 0)
        }
    }

    func next() {
        guard !tracks.isEmpty else { return }
        let n = (currentIndex ?? -1) + 1
        play(index: n % tracks.count)
    }

    func previous() {
        guard !tracks.isEmpty else { return }
        if let p = player, p.currentTime > 3 {
            p.currentTime = 0
            return
        }
        let n = (currentIndex ?? 0) - 1
        play(index: n < 0 ? tracks.count - 1 : n)
    }

    func stop() {
        fadeTask?.cancel()
        player?.stop()
        player = nil
        isPlaying = false
    }

    func toggleRepeatOne() {
        repeatOne.toggle()
        player?.numberOfLoops = repeatOne ? -1 : 0
    }

    func setVolume(_ value: Float) {
        volume = value
        player?.volume = value
    }

    /// Baixa o volume aos poucos e pausa (bom para quando você começa a falar).
    func fadeOutAndPause(seconds: TimeInterval = 3) {
        guard let p = player, p.isPlaying else { return }
        p.setVolume(0, fadeDuration: seconds)
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            p.pause()
            p.volume = self.volume
            self.isPlaying = false
        }
    }

    // MARK: Interno

    private func trackFinished() {
        guard let i = currentIndex else { return }
        if i + 1 < tracks.count {
            play(index: i + 1)
        } else if loopPlaylist {
            play(index: 0)
        } else {
            isPlaying = false
        }
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }
}
