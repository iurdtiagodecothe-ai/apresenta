import AVFoundation
import Observation

/// Entradas de áudio disponíveis (microfone do iPad, câmera USB, fones, interface de áudio…).
@MainActor @Observable
final class MicChoices {
    struct Choice: Identifiable {
        let id: String
        let name: String
        let isBuiltIn: Bool
    }

    var choices: [Choice] = []
    var selectedID: String?
    @ObservationIgnored private var token: NSObjectProtocol?

    func start() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? s.setActive(true)
        refresh()
        if token == nil {
            token = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
    }

    func refresh() {
        let s = AVAudioSession.sharedInstance()
        choices = (s.availableInputs ?? []).map {
            Choice(id: $0.uid, name: $0.portName, isBuiltIn: $0.portType == .builtInMic)
        }
        selectedID = s.currentRoute.inputs.first?.uid
    }

    func select(_ id: String) {
        let s = AVAudioSession.sharedInstance()
        if let port = s.availableInputs?.first(where: { $0.uid == id }) {
            try? s.setPreferredInput(port)
        }
        refresh()
    }
}

enum ExternalCameras {
    /// Câmeras USB (UVC) e Câmera de Continuidade ligadas ao iPad.
    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        ).devices
    }

    static func isExternal(_ d: AVCaptureDevice) -> Bool {
        d.deviceType == .external || d.deviceType == .continuityCamera
    }
}

extension AVCaptureDevice {
    /// O Center Stage só funciona em alguns formatos da câmera. Escolhe um (perto de 1080p).
    @discardableResult
    func selectCenterStageFormat() -> Bool {
        let candidates = formats.filter { $0.isCenterStageSupported }
        guard !candidates.isEmpty else { return false }
        if activeFormat.isCenterStageSupported { return true }
        let best = candidates.min { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return abs(Int(da.width) - 1920) < abs(Int(db.width) - 1920)
        }
        guard let best else { return false }
        do {
            try lockForConfiguration()
            activeFormat = best
            unlockForConfiguration()
            return true
        } catch {
            return false
        }
    }
}
