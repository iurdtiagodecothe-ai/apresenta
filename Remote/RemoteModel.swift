import SwiftUI
import UIKit

@MainActor
@Observable
final class RemoteModel {
    enum Phase: Equatable {
        case starting
        case pairing
        case connecting(String)
        case connected
        case reconnecting
    }

    var phase: Phase = .starting
    var hosts: [FoundHost] = []
    var code = "0000"
    var log: [String] = []
    var libraryName = ""
    var status = PlayStatus()
    var positionBaseMs = 0
    var positionDate = Date()
    var volume = 0
    var volumeLocked = true
    var artwork: UIImage?
    var playlists: [Playlist] = []
    var pinned: [String] = []
    var speakers: [Speaker] = []
    var queue: [QueueItem] = []

    @ObservationIgnored private var albumsCache: [LibraryGroup]?
    @ObservationIgnored private var artistsCache: [LibraryGroup]?
    @ObservationIgnored private let thumbCache = NSCache<NSString, UIImage>()
    @ObservationIgnored private var client: DACPClient?
    @ObservationIgnored private var server: PairingServer?
    @ObservationIgnored private let finder = HostFinder()
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var lastHost: FoundHost?
    @ObservationIgnored private var isConnecting = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    // MARK: Início

    private var guid: String {
        if let saved = defaults.string(forKey: "guid") { return saved }
        let fresh = String(format: "%016llX", UInt64.random(in: 1...UInt64.max))
        defaults.set(fresh, forKey: "guid")
        return fresh
    }

    func start() {
        if started { return }
        started = true
        pinned = defaults.stringArray(forKey: "pinned") ?? []
        finder.onUpdate = { [weak self] found in
            Task { @MainActor in self?.hostsChanged(found) }
        }
        finder.start()
        if defaults.string(forKey: "serviceName") != nil {
            phase = .connecting("procurando o computador")
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if self.phase != .connected && !self.isConnecting { self.startPairing() }
            }
        } else {
            startPairing()
        }
    }

    func startPairing() {
        statusTask?.cancel()
        client = nil
        phase = .pairing
        code = String(format: "%04d", Int.random(in: 0...9999))
        server?.stop()
        let s = PairingServer(guid: guid, deviceName: "Remote Culto")
        s.onLog = { [weak self] line in Task { @MainActor in self?.addLog(line) } }
        s.onPaired = { [weak self] name in Task { @MainActor in self?.paired(serviceName: name) } }
        do {
            try s.start(code: code)
            server = s
            addLog("Aguardando o código \(code)")
        } catch {
            addLog("Não consegui abrir o pareamento: \(error.localizedDescription)")
        }
    }

    private func paired(serviceName: String) {
        defaults.set(serviceName, forKey: "serviceName")
        phase = .connecting("pareado, procurando a biblioteca")
        if let host = hosts.first(where: { matches($0, serviceName) }) {
            connect(to: host)
        }
    }

    private func matches(_ host: FoundHost, _ name: String) -> Bool {
        !name.isEmpty && host.id.caseInsensitiveCompare(name) == .orderedSame
    }

    private func hostsChanged(_ found: [FoundHost]) {
        hosts = found
        guard !isConnecting, phase != .connected, phase != .reconnecting else { return }
        guard let saved = defaults.string(forKey: "serviceName") else { return }
        if let host = found.first(where: { matches($0, saved) }) {
            if case .pairing = phase { return }
            connect(to: host)
        }
    }

    func connectManual(_ host: FoundHost) {
        connect(to: host)
    }

    // MARK: Conexão

    private func connect(to host: FoundHost) {
        if isConnecting { return }
        isConnecting = true
        let previous = phase
        phase = .connecting(host.library)
        Task { @MainActor in
            let c = DACPClient(host: host.address, port: host.port, guid: guid)
            c.onLog = { [weak self] line in Task { @MainActor in self?.addLog(line) } }
            do {
                try await c.login()
                client = c
                lastHost = host
                libraryName = host.library
                defaults.set(host.id, forKey: "serviceName")
                server?.stop()
                server = nil
                phase = .connected
                isConnecting = false
                await loadInitial(c)
                startStatusLoop()
            } catch {
                addLog("Falha ao conectar: \(error.localizedDescription)")
                isConnecting = false
                if previous == .pairing && server != nil {
                    phase = .pairing
                } else {
                    startPairing()
                }
            }
        }
    }

    private func loadInitial(_ c: DACPClient) async {
        if let v = try? await c.getVolume() { volume = v }
        await reloadPlaylists()
    }

    func reloadPlaylists() async {
        guard let c = client else { return }
        do {
            playlists = try await c.playlists()
            addLog("\(playlists.count) playlists carregadas")
        } catch {
            addLog("Playlists: \(error.localizedDescription)")
        }
    }

    func tracks(in playlist: Playlist) async -> [RemoteTrack] {
        guard let c = client else { return [] }
        do {
            return try await c.tracks(in: playlist)
        } catch {
            addLog("Faixas: \(error.localizedDescription)")
            return []
        }
    }

    private func startStatusLoop() {
        statusTask?.cancel()
        statusTask = Task { @MainActor in
            var revision = 1
            var failures = 0
            while !Task.isCancelled {
                guard let c = client else { return }
                let started = Date()
                do {
                    if let st = try await c.status(revision: revision) {
                        revision = st.revision
                        apply(st)
                    }
                    failures = 0
                    if phase == .reconnecting { phase = .connected }
                    // Resposta vazia ou imediata demais: espera um pouco para não ficar em laço rápido
                    if Date().timeIntervalSince(started) < 0.4 {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                } catch {
                    if Task.isCancelled { return }
                    if (error as? URLError)?.code == .timedOut { continue }
                    failures += 1
                    addLog("Falha ao ler o estado (\(failures)): \(error.localizedDescription)")
                    if failures >= 2 {
                        phase = .reconnecting
                        if await relogin() {
                            revision = 1
                            failures = 0
                            phase = .connected
                            if let v = try? await client?.getVolume() { volume = v }
                        } else {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                        }
                    } else {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                    if failures >= 8 {
                        startPairing()
                        return
                    }
                }
            }
        }
    }

    /// Refaz o login em silêncio (sem sair da tela atual)
    private func relogin() async -> Bool {
        guard let host = hosts.first(where: { $0.id == lastHost?.id }) ?? lastHost else { return false }
        let c = DACPClient(host: host.address, port: host.port, guid: guid)
        c.onLog = { [weak self] line in Task { @MainActor in self?.addLog(line) } }
        do {
            try await c.login()
            client = c
            lastHost = host
            addLog("Sessão renovada")
            return true
        } catch {
            addLog("Não consegui renovar a sessão: \(error.localizedDescription)")
            return false
        }
    }

    private func apply(_ st: PlayStatus) {
        if st == status { return }
        let changed = st.title != status.title || st.album != status.album
        status = st
        positionBaseMs = max(0, st.totalMs - st.remainingMs)
        positionDate = Date()
        if changed { loadArtwork() }
    }

    private func loadArtwork() {
        guard let c = client else { return }
        Task { @MainActor in
            if let data = await c.artwork() {
                artwork = UIImage(data: data)
            } else {
                artwork = nil
            }
        }
    }

    // MARK: Aviso na tela

    var notice: String?

    func notify(_ text: String) {
        notice = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if notice == text { notice = nil }
        }
    }

    func forgetAndPair() {
        defaults.removeObject(forKey: "serviceName")
        isConnecting = false
        startPairing()
    }

    // MARK: Comandos

    func position(at date: Date) -> Double {
        guard status.isPlaying else { return Double(positionBaseMs) }
        let elapsed = date.timeIntervalSince(positionDate) * 1000
        return min(Double(max(status.totalMs, 1)), Double(positionBaseMs) + elapsed)
    }

    private func run(_ label: String, _ action: @escaping (DACPClient) async throws -> Void) {
        Task { @MainActor in
            guard let c = client else {
                notify("Sem conexão com o computador")
                return
            }
            do {
                try await action(c)
            } catch {
                addLog("\(label): \(error.localizedDescription). Tentando de novo…")
                // A sessão pode ter expirado: renova e tenta mais uma vez
                if await relogin(), let c2 = client {
                    do {
                        try await action(c2)
                    } catch {
                        addLog("\(label): \(error.localizedDescription)")
                        notify("Não consegui executar: \(label)")
                    }
                } else {
                    notify("Sem conexão com o computador")
                }
            }
        }
    }

    // MARK: Pausa com fade (como no Apresenta)

    var fading = false
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var fadeOriginal = 0

    func playPause() {
        if fading {
            cancelFade()
            return
        }
        if status.isPlaying {
            fadeOutAndPause()
        } else {
            status.state = 4
            positionBaseMs = Int(position(at: Date()))
            positionDate = Date()
            run("tocar") { try await $0.command("playpause") }
        }
    }

    private func fadeOutAndPause(seconds: Double = 3) {
        guard let c = client else { return }
        fadeTask?.cancel()
        fading = true
        fadeTask = Task { @MainActor in
            let original = (try? await c.getVolume()) ?? volume
            fadeOriginal = original
            if original <= 0 {
                try? await c.command("pause")
                status.state = 3
                fading = false
                return
            }
            let start = Date()
            while !Task.isCancelled {
                let t = Date().timeIntervalSince(start)
                if t >= seconds { break }
                let v = Int((Double(original) * (1 - t / seconds)).rounded())
                try? await c.setVolume(v)
                volume = v
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            if Task.isCancelled { return }
            try? await c.setVolume(0)
            try? await c.command("pause")
            status.state = 3
            positionBaseMs = Int(position(at: Date()))
            positionDate = Date()
            try? await Task.sleep(nanoseconds: 500_000_000)
            try? await c.setVolume(original)
            volume = original
            fading = false
        }
    }

    /// Toque durante o fade: volta o volume e segue tocando
    private func cancelFade() {
        fadeTask?.cancel()
        fadeTask = nil
        fading = false
        let original = fadeOriginal
        volume = original
        run("volume") { try await $0.setVolume(original) }
    }

    func next() { run("próxima") { try await $0.command("nextitem") } }
    func previous() { run("anterior") { try await $0.command("previtem") } }

    func toggleShuffle() {
        let on = !status.shuffle
        status.shuffle = on
        run("aleatório") { try await $0.setShuffle(on) }
    }

    func cycleRepeat() {
        let next = status.repeatMode == 0 ? 2 : (status.repeatMode == 2 ? 1 : 0)
        status.repeatMode = next
        run("repetir") { try await $0.setRepeat(next) }
    }

    func commitVolume() {
        let v = volume
        run("volume") { try await $0.setVolume(v) }
    }

    func seek(ms: Int) {
        positionBaseMs = ms
        positionDate = Date()
        run("posição") { try await $0.seek(ms: ms) }
    }

    func play(_ playlist: Playlist, from track: RemoteTrack? = nil) {
        run("tocar playlist") { try await $0.play(playlist: playlist, from: track) }
    }


    // MARK: Biblioteca e busca

    func groups(_ kind: GroupKind, query: String? = nil) async -> [LibraryGroup] {
        if query == nil {
            if kind == .albums, let cached = albumsCache { return cached }
            if kind == .artists, let cached = artistsCache { return cached }
        }
        guard let c = client else { return [] }
        do {
            let list = try await c.groups(kind, query: query)
            if query == nil {
                if kind == .albums { albumsCache = list } else { artistsCache = list }
            }
            return list
        } catch {
            addLog("Biblioteca: \(error.localizedDescription)")
            return []
        }
    }

    func songs(query: String) async -> [RemoteTrack] {
        guard let c = client else { return [] }
        do {
            return try await c.songs(query: query)
        } catch {
            addLog("Músicas: \(error.localizedDescription)")
            return []
        }
    }

    func search(_ term: String) async -> SearchResults {
        guard let c = client else { return SearchResults() }
        return (try? await c.search(term)) ?? SearchResults()
    }

    func thumbnail(_ group: LibraryGroup) async -> UIImage? {
        let key = "\(group.kind)-\(group.id)" as NSString
        if let hit = thumbCache.object(forKey: key) { return hit }
        guard let c = client, let data = await c.groupArtwork(group), let image = UIImage(data: data) else { return nil }
        thumbCache.setObject(image, forKey: key)
        return image
    }

    func play(query: String, index: Int) {
        run("tocar") { try await $0.play(query: query, index: index) }
    }

    func enqueue(query: String, next: Bool) {
        run("fila") { try await $0.enqueue(query: query, next: next) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            await loadQueue()
        }
    }

    // MARK: Up Next

    func loadQueue() async {
        guard let c = client else { return }
        do {
            let all = try await c.upNext()
            if let current = all.firstIndex(where: { $0.title == status.title }) {
                queue = Array(all.dropFirst(current + 1))
            } else {
                queue = all
            }
        } catch {
            addLog("Up Next: \(error.localizedDescription)")
        }
    }

    // MARK: AirPlay

    func loadSpeakers() async {
        guard let c = client else { return }
        do {
            speakers = try await c.speakers()
        } catch {
            addLog("AirPlay: \(error.localizedDescription)")
        }
    }

    func setSpeaker(_ speaker: Speaker, active: Bool) {
        guard let i = speakers.firstIndex(where: { $0.id == speaker.id }) else { return }
        var updated = speakers
        updated[i].active = active
        let ids = updated.filter { $0.active }.map { $0.id }
        if ids.isEmpty { return }
        speakers = updated
        run("alto-falantes") { try await $0.setSpeakers(ids) }
    }

    func setSpeakerVolumeLocal(_ speaker: Speaker, _ value: Int) {
        guard let i = speakers.firstIndex(where: { $0.id == speaker.id }) else { return }
        speakers[i].volume = value
    }

    func commitSpeakerVolume(_ speaker: Speaker) {
        guard let current = speakers.first(where: { $0.id == speaker.id }) else { return }
        run("volume da caixa") { try await $0.setSpeakerVolume(current, current.volume) }
    }

    // MARK: Playlists fixadas

    func isPinned(_ playlist: Playlist) -> Bool {
        pinned.contains(playlist.persistent)
    }

    func togglePin(_ playlist: Playlist) {
        if let i = pinned.firstIndex(of: playlist.persistent) {
            pinned.remove(at: i)
        } else {
            pinned.append(playlist.persistent)
        }
        defaults.set(pinned, forKey: "pinned")
    }

    // MARK: Diagnóstico

    func addLog(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date()))  \(line)")
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }
}
