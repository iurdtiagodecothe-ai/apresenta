import Foundation

/// Fala com o iTunes/Música do computador (protocolo do iTunes Remote).
final class DACPClient {
    let host: String
    let port: Int
    private let guid: String
    private(set) var sessionID = 0
    private(set) var dbID = 1
    private(set) var dbPersistent = ""
    var onLog: ((String) -> Void)?

    private let session: URLSession
    private let pollSession: URLSession

    init(host: String, port: Int, guid: String) {
        self.host = host
        self.port = port
        self.guid = guid
        let normal = URLSessionConfiguration.ephemeral
        normal.timeoutIntervalForRequest = 15
        session = URLSession(configuration: normal)
        let long = URLSessionConfiguration.ephemeral
        long.timeoutIntervalForRequest = 130
        long.timeoutIntervalForResource = 130
        pollSession = URLSession(configuration: long)
    }

    /// Codifica um valor para a URL (mantém a vírgula)
    static func q(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~,")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private func get(_ pathAndQuery: String, poll: Bool = false) async throws -> Data {
        guard let url = URL(string: "http://\(host):\(port)\(pathAndQuery)") else { throw DACPError.badURL }
        var req = URLRequest(url: url)
        req.setValue("1", forHTTPHeaderField: "Viewer-Only-Client")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, resp) = try await (poll ? pollSession : session).data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !poll {
            let short = pathAndQuery.replacingOccurrences(of: "session-id=\(sessionID)", with: "")
            onLog?("\(code)  \(short.prefix(110))")
        }
        if code >= 400 { throw DACPError.http(code) }
        return data
    }

    // MARK: Conexão

    func login() async throws {
        let data = try await get("/login?pairing-guid=0x\(guid)")
        guard let sid = DMAP.root(data)?.child("mlid") else { throw DACPError.bad("login") }
        sessionID = sid.int
        let dbData = try await get("/databases?session-id=\(sessionID)")
        let items = DMAP.root(dbData)?.child("mlcl")?.all("mlit") ?? []
        let library = items.first { $0.child("mdbk")?.int == 1 } ?? items.first
        dbID = library?.child("miid")?.int ?? 1
        dbPersistent = library?.child("mper")?.hex64 ?? ""
        onLog?("Sessão \(sessionID), biblioteca \(dbID)")
    }

    // MARK: Controles

    func command(_ name: String) async throws {
        _ = try await get("/ctrl-int/1/\(name)?session-id=\(sessionID)")
    }

    func setVolume(_ percent: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dmcp.volume=\(percent).000000&session-id=\(sessionID)")
    }

    func getVolume() async throws -> Int {
        let data = try await get("/ctrl-int/1/getproperty?properties=dmcp.volume&session-id=\(sessionID)")
        return DMAP.root(data)?.child("cmvo")?.int ?? 0
    }

    func seek(ms: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.playingtime=\(ms)&session-id=\(sessionID)")
    }

    func setShuffle(_ on: Bool) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.shufflestate=\(on ? 1 : 0)&session-id=\(sessionID)")
    }

    func setRepeat(_ mode: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?dacp.repeatstate=\(mode)&session-id=\(sessionID)")
    }

    // MARK: Estado

    func status(revision: Int) async throws -> PlayStatus? {
        let data = try await get("/ctrl-int/1/playstatusupdate?revision-number=\(revision)&session-id=\(sessionID)", poll: true)
        guard !data.isEmpty, let root = DMAP.root(data), root.tag == "cmst" else { return nil }
        var s = PlayStatus()
        for n in root.children {
            switch n.tag {
            case "cmsr": s.revision = n.int
            case "caps": s.state = n.int
            case "cash": s.shuffle = n.int != 0
            case "carp": s.repeatMode = n.int
            case "cann": s.title = n.string
            case "cana": s.artist = n.string
            case "canl": s.album = n.string
            case "cast": s.totalMs = n.int
            case "cant": s.remainingMs = n.int
            default: break
            }
        }
        return s
    }

    func artwork() async -> Data? {
        guard let data = try? await get("/ctrl-int/1/nowplayingartwork?mw=600&mh=600&session-id=\(sessionID)"),
              !data.isEmpty else { return nil }
        return data
    }

    // MARK: Biblioteca

    func playlists() async throws -> [Playlist] {
        let meta = "dmap.itemname,dmap.itemcount,dmap.itemid,dmap.persistentid,daap.baseplaylist,com.apple.itunes.special-playlist,dmap.parentcontainerid"
        let data = try await get("/databases/\(dbID)/containers?session-id=\(sessionID)&meta=\(Self.q(meta))")
        guard let root = DMAP.root(data) else { throw DACPError.bad("playlists") }
        var result: [Playlist] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            if item.child("abpl") != nil { continue }
            if let special = item.child("aeSP"), special.int != 0 { continue }
            let name = item.child("minm")?.string ?? ""
            if name.isEmpty { continue }
            result.append(Playlist(
                id: item.child("miid")?.int ?? 0,
                persistent: item.child("mper")?.hex64 ?? "",
                name: name,
                count: item.child("mimc")?.int ?? 0))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func tracks(in playlist: Playlist) async throws -> [RemoteTrack] {
        let meta = "dmap.itemname,dmap.itemid,daap.songartist,daap.songalbum,dmap.containeritemid,daap.songtime"
        let data = try await get("/databases/\(dbID)/containers/\(playlist.id)/items?session-id=\(sessionID)&meta=\(Self.q(meta))&type=music")
        guard let root = DMAP.root(data) else { throw DACPError.bad("faixas") }
        var result: [RemoteTrack] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            result.append(RemoteTrack(
                id: item.child("miid")?.int ?? 0,
                containerItemID: item.child("mcti")?.int ?? 0,
                name: item.child("minm")?.string ?? "",
                artist: item.child("asar")?.string ?? "",
                album: item.child("asal")?.string ?? "",
                ms: item.child("astm")?.int ?? 0))
        }
        return result
    }

    /// Toca uma playlist (a partir de uma faixa, ou do começo)
    func play(playlist: Playlist, from track: RemoteTrack?) async throws {
        var start = track
        if start == nil {
            let list = try await tracks(in: playlist)
            guard let first = list.first else { throw DACPError.bad("playlist vazia") }
            start = first
        }
        guard let startTrack = start else { return }
        func spec(_ key: String, _ value: String) -> String {
            "&\(key)=\(Self.q("'\(value)'"))"
        }
        var path = "/ctrl-int/1/playspec?session-id=\(sessionID)"
        path += spec("database-spec", "dmap.persistentid:\(dbPersistent)")
        path += spec("container-spec", "dmap.persistentid:\(playlist.persistent)")
        path += spec("container-item-spec", "dmap.containeritemid:0x" + String(startTrack.containerItemID, radix: 16))
        do {
            _ = try await get(path)
        } catch {
            // Plano B: toca só a música escolhida
            onLog?("playspec falhou, tentando tocar a música direto")
            try await play(query: "('dmap.itemid:\(startTrack.id)')", index: 0)
        }
    }

    // MARK: Álbuns, artistas, músicas e busca

    func groups(_ kind: GroupKind, query: String? = nil) async throws -> [LibraryGroup] {
        let meta = "dmap.itemname,dmap.itemid,dmap.persistentid,daap.songartist,daap.songyear,dmap.itemcount"
        let type = kind == .albums ? "albums" : "artists"
        let sort = kind == .albums ? "album" : "name"
        var path = "/databases/\(dbID)/groups?session-id=\(sessionID)&meta=\(Self.q(meta))&type=music&group-type=\(type)&sort=\(sort)&include-sort-headers=0"
        if let query = query { path += "&query=\(Self.q(query))" }
        let data = try await get(path)
        guard let root = DMAP.root(data) else { throw DACPError.bad("grupos") }
        var result: [LibraryGroup] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            let name = item.child("minm")?.string ?? ""
            result.append(LibraryGroup(
                id: item.child("miid")?.int ?? 0,
                persistent: item.child("mper")?.uint64 ?? 0,
                name: name.isEmpty ? "(Sem nome)" : name,
                artist: item.child("asar")?.string ?? "",
                year: item.child("asyr")?.int ?? 0,
                count: item.child("mimc")?.int ?? 0,
                kind: kind))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func songs(query: String) async throws -> [RemoteTrack] {
        let meta = "dmap.itemname,dmap.itemid,daap.songartist,daap.songalbum,daap.songtime,daap.songtracknumber"
        let path = "/databases/\(dbID)/items?session-id=\(sessionID)&meta=\(Self.q(meta))&type=music&sort=album&query=\(Self.q(query))"
        let data = try await get(path)
        guard let root = DMAP.root(data) else { throw DACPError.bad("músicas") }
        var result: [RemoteTrack] = []
        for item in root.child("mlcl")?.all("mlit") ?? [] {
            result.append(RemoteTrack(
                id: item.child("miid")?.int ?? 0,
                containerItemID: 0,
                name: item.child("minm")?.string ?? "",
                artist: item.child("asar")?.string ?? "",
                album: item.child("asal")?.string ?? "",
                ms: item.child("astm")?.int ?? 0,
                number: item.child("astn")?.int ?? 0))
        }
        return result
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }

    func search(_ term: String) async throws -> SearchResults {
        let t = Self.escape(term)
        let songQuery = "('dmap.itemname:*\(t)*','daap.songartist:*\(t)*','daap.songalbum:*\(t)*')"
        let albumQuery = "('daap.songalbum:*\(t)*','daap.songartist:*\(t)*')"
        let artistQuery = "('daap.songartist:*\(t)*')"
        async let songs = try? self.songs(query: songQuery)
        async let albums = try? self.groups(.albums, query: albumQuery)
        async let artists = try? self.groups(.artists, query: artistQuery)
        var out = SearchResults()
        out.songs = await songs ?? []
        out.albums = await albums ?? []
        out.artists = await artists ?? []
        return out
    }

    /// Toca o resultado de uma consulta, começando na posição `index`
    func play(query: String, index: Int) async throws {
        _ = try await get("/ctrl-int/1/cue?command=play&query=\(Self.q(query))&index=\(index)&sort=album&session-id=\(sessionID)")
    }

    func groupArtwork(_ group: LibraryGroup) async -> Data? {
        let type = group.kind == .albums ? "albums" : "artists"
        let path = "/databases/\(dbID)/groups/\(group.id)/extra_data/artwork?session-id=\(sessionID)&mw=120&mh=120&group-type=\(type)"
        guard let data = try? await get(path), !data.isEmpty else { return nil }
        return data
    }

    // MARK: Up Next

    func upNext() async throws -> [QueueItem] {
        let data = try await get("/ctrl-int/1/playqueue-contents?span=50&session-id=\(sessionID)")
        guard let root = DMAP.root(data) else { throw DACPError.bad("fila") }
        var found: [DMAPNode] = []
        func walk(_ node: DMAPNode) {
            for child in node.children {
                if child.tag == "mlit" { found.append(child) } else { walk(child) }
            }
        }
        walk(root)
        var result: [QueueItem] = []
        for (i, item) in found.enumerated() {
            let title = item.child("ceQn")?.string ?? item.child("minm")?.string ?? ""
            let artist = item.child("ceQr")?.string ?? item.child("asar")?.string ?? ""
            result.append(QueueItem(id: i, title: title.isEmpty ? "Item \(i + 1)" : title, artist: artist))
        }
        return result
    }

    func enqueue(query: String, next: Bool) async throws {
        _ = try await get("/ctrl-int/1/playqueue-edit?command=add&query=\(Self.q(query))&sort=album&mode=\(next ? 1 : 3)&session-id=\(sessionID)")
    }

    // MARK: AirPlay

    func speakers() async throws -> [Speaker] {
        let data = try await get("/ctrl-int/1/getspeakers?session-id=\(sessionID)")
        guard let root = DMAP.root(data) else { throw DACPError.bad("alto-falantes") }
        var result: [Speaker] = []
        for item in root.all("mdcl") {
            result.append(Speaker(
                id: item.child("msma")?.uint64 ?? 0,
                name: item.child("minm")?.string ?? "Alto-falante",
                active: (item.child("caia")?.int ?? 0) != 0,
                volume: item.child("cmvo")?.int ?? 0))
        }
        return result
    }

    func setSpeakers(_ ids: [UInt64]) async throws {
        let list = ids.map { $0 == 0 ? "0" : "0x" + String($0, radix: 16, uppercase: true) }.joined(separator: ",")
        _ = try await get("/ctrl-int/1/setspeakers?speaker-id=\(Self.q(list))&session-id=\(sessionID)")
    }

    func setSpeakerVolume(_ speaker: Speaker, _ percent: Int) async throws {
        _ = try await get("/ctrl-int/1/setproperty?include-speaker-id=\(Self.q(speaker.idText))&dmcp.volume=\(percent).000000&session-id=\(sessionID)")
    }
}
