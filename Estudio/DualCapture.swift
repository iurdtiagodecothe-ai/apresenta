import AVFoundation
import Observation
import Photos
import UIKit

// MARK: - Gravação dupla: um vídeo vertical (9:16) e um horizontal (16:9) da mesma filmagem
// A câmera grava uma imagem só (de preferência em 4K); depois da gravação o app recorta
// o centro dessa imagem em dois vídeos: um em pé e um deitado.

enum DualQuality: String, CaseIterable, Identifiable {
    case uhd, fhd
    var id: String { rawValue }
    var title: String { self == .uhd ? "4K (melhor para o vertical)" : "1080p (mais leve)" }
}

enum DualTarget {
    case vertical, horizontal

    var aspect: CGFloat { self == .vertical ? 9.0 / 16.0 : 16.0 / 9.0 }
    var label: String { self == .vertical ? "Vertical 9:16" : "Horizontal 16:9" }
    var fileTag: String { self == .vertical ? "Vertical" : "Horizontal" }
}

struct DualResult: Identifiable {
    let id = UUID()
    let target: DualTarget
    let url: URL
    var label: String { target.label }
}

enum DualError: LocalizedError {
    case noVideo
    case exportFailed
    case photosDenied

    var errorDescription: String? {
        switch self {
        case .noVideo: return "Não encontrei imagem na gravação."
        case .exportFailed: return "Não consegui preparar o vídeo. Tente de novo."
        case .photosDenied: return "Sem permissão para salvar nas Fotos. Libere em Ajustes do iPad."
        }
    }
}

@MainActor @Observable
final class DualCapture: NSObject, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()

    var position: AVCaptureDevice.Position = .front
    var quality: DualQuality = .uhd
    var isRecording = false
    var elapsed: Double = 0
    var denied = false
    var processing = false
    var message: String?
    var results: [DualResult] = []
    var micLevel: Float = -160

    var wantVertical = true
    var wantHorizontal = true
    var saveToPhotos = true

    @ObservationIgnored private let output = AVCaptureMovieFileOutput()
    @ObservationIgnored private var videoInput: AVCaptureDeviceInput?
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var configured = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private let queue = DispatchQueue(label: "estudio.dual")

    /// Ângulo que deixa a imagem em pé de acordo com a posição do aparelho.
    var previewAngle: CGFloat? { rotation?.videoRotationAngleForHorizonLevelPreview }

    // MARK: Início / fim

    func start() async {
        let video = await AVCaptureDevice.requestAccess(for: .video)
        let audio = await AVCaptureDevice.requestAccess(for: .audio)
        guard video else {
            denied = true
            return
        }
        if !configured {
            configured = true
            session.beginConfiguration()
            if audio,
               let mic = AVCaptureDevice.default(for: .audio),
               let micInput = try? AVCaptureDeviceInput(device: mic),
               session.canAddInput(micInput) {
                session.addInput(micInput)
            }
            if session.canAddOutput(output) { session.addOutput(output) }
            session.commitConfiguration()
            setCamera(position)
        } else {
            applyQuality()
        }
        let s = session
        queue.async { if !s.isRunning { s.startRunning() } }

        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self else { return }
                if self.output.isRecording {
                    self.elapsed = self.output.recordedDuration.seconds
                }
                if let ch = self.output.connection(with: .audio)?.audioChannels.first {
                    self.micLevel = ch.averagePowerLevel
                }
            }
        }
    }

    func stop() {
        ticker?.cancel()
        if output.isRecording { output.stopRecording() }
        let s = session
        queue.async { if s.isRunning { s.stopRunning() } }
    }

    // MARK: Câmera e qualidade

    func flip() {
        guard !isRecording else { return }
        setCamera(position == .front ? .back : .front)
    }

    func setQuality(_ q: DualQuality) {
        quality = q
        guard !isRecording else { return }
        session.beginConfiguration()
        applyPresetLocked()
        session.commitConfiguration()
    }

    private func applyQuality() {
        session.beginConfiguration()
        applyPresetLocked()
        session.commitConfiguration()
    }

    private func setCamera(_ pos: AVCaptureDevice.Position) {
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: pos)
                ?? AVCaptureDevice.default(for: .video) else { return }
        session.beginConfiguration()
        if let old = videoInput { session.removeInput(old) }
        if let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
            device = d
            position = d.position
        }
        applyPresetLocked()
        session.commitConfiguration()
        rotation = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil)
    }

    private func applyPresetLocked() {
        let wanted: AVCaptureSession.Preset = quality == .uhd ? .hd4K3840x2160 : .hd1920x1080
        if session.canSetSessionPreset(wanted) {
            session.sessionPreset = wanted
        } else if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
            if quality == .uhd { message = "Esta câmera não grava em 4K. Usando 1080p." }
        } else {
            session.sessionPreset = .high
        }
    }

    // MARK: Gravar

    func startRecording() {
        guard !isRecording, !processing, session.isRunning else { return }
        let url = URL.temporaryDirectory.appending(path: "dual-\(UUID().uuidString).mov")
        if let c = output.connection(with: .video) {
            if let angle = rotation?.videoRotationAngleForHorizonLevelCapture,
               c.isVideoRotationAngleSupported(angle) {
                c.videoRotationAngle = angle
            }
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = false
            }
        }
        output.startRecording(to: url, recordingDelegate: self)
        elapsed = 0
        isRecording = true
    }

    func stopRecording() {
        guard output.isRecording else { return }
        output.stopRecording()
    }

    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let finishedOK = error == nil
            || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true
        Task { @MainActor in
            self.isRecording = false
            guard finishedOK else {
                self.message = "A gravação falhou. Tente de novo."
                return
            }
            await self.process(outputFileURL)
        }
    }

    // MARK: Gerar os dois vídeos

    private func process(_ master: URL) async {
        processing = true
        defer { processing = false }
        var targets: [DualTarget] = []
        if wantVertical { targets.append(.vertical) }
        if wantHorizontal { targets.append(.horizontal) }
        if targets.isEmpty { targets = [.vertical] }

        do {
            var made: [DualResult] = []
            for t in targets {
                let url = try await DualExport.make(master: master, target: t)
                made.append(DualResult(target: t, url: url))
            }
            try? FileManager.default.removeItem(at: master)
            if saveToPhotos {
                do {
                    for r in made { try await DualExport.saveToPhotos(r.url) }
                    message = "Salvo nas Fotos."
                } catch {
                    message = error.localizedDescription
                }
            }
            results = made
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - Recorte e exportação

enum DualExport {
    static func make(master: URL, target: DualTarget) async throws -> URL {
        let asset = AVURLAsset(url: master)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw DualError.noVideo
        }
        let natural = try await track.load(.naturalSize)
        let t = try await track.load(.preferredTransform)
        let duration = try await asset.load(.duration)
        let fps = try await track.load(.nominalFrameRate)

        // Tamanho da imagem já em pé
        let r = CGRect(origin: .zero, size: natural).applying(t)
        let upW = abs(r.width)
        let upH = abs(r.height)
        guard upW > 0, upH > 0 else { throw DualError.noVideo }

        // Recorte central na proporção desejada
        let want = target.aspect
        var cw = upW
        var ch = upH
        if upW / upH > want { cw = upH * want } else { ch = upW / want }
        let cx = (upW - cw) / 2
        let cy = (upH - ch) / 2

        // Tamanho final (até 1920 no lado maior, números pares)
        var outW: CGFloat
        var outH: CGFloat
        if target == .vertical {
            outH = min(1920, ch)
            outW = outH * 9 / 16
        } else {
            outW = min(1920, cw)
            outH = outW * 9 / 16
        }
        outW = max(2, (outW / 2).rounded(.down) * 2)
        outH = max(2, (outH / 2).rounded(.down) * 2)
        let scale = outW / cw

        let transform = t
            .concatenating(CGAffineTransform(translationX: -r.minX - cx, y: -r.minY - cy))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))

        let comp = AVMutableVideoComposition()
        comp.renderSize = CGSize(width: outW, height: outH)
        let rate = fps > 1 ? Int32(min(60, max(24, fps.rounded()))) : 30
        comp.frameDuration = CMTime(value: 1, timescale: rate)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(transform, at: .zero)
        instruction.layerInstructions = [layer]
        comp.instructions = [instruction]

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = fmt.string(from: Date())
        let out = URL.temporaryDirectory.appending(path: "\(target.fileTag)-\(stamp)-\(UUID().uuidString.prefix(4)).mp4")
        try? FileManager.default.removeItem(at: out)

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw DualError.exportFailed
        }
        export.videoComposition = comp
        export.outputURL = out
        export.outputFileType = .mp4

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { cont.resume() }
        }
        guard export.status == .completed else {
            throw export.error ?? DualError.exportFailed
        }
        return out
    }

    static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw DualError.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
