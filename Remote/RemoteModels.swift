import Foundation

struct FoundHost: Identifiable, Hashable {
    let id: String        // nome do serviço Bonjour
    let library: String   // nome da biblioteca (ex.: "LDS's Library")
    let address: String
    let port: Int
}

struct Playlist: Identifiable, Hashable {
    let id: Int
    let persistent: String
    let name: String
    let count: Int
}

struct RemoteTrack: Identifiable, Hashable {
    let id: Int
    let containerItemID: Int
    let name: String
    let artist: String
    let album: String
    let ms: Int
    var number = 0
}

struct PlayStatus: Equatable {
    var revision = 1
    var state = 2          // 2 parado, 3 pausado, 4 tocando
    var shuffle = false
    var repeatMode = 0     // 0 desligado, 1 uma música, 2 todas
    var title = ""
    var artist = ""
    var album = ""
    var totalMs = 0
    var remainingMs = 0
    var isPlaying: Bool { state == 4 }

    static func == (a: PlayStatus, b: PlayStatus) -> Bool {
        a.state == b.state && a.shuffle == b.shuffle && a.repeatMode == b.repeatMode
            && a.title == b.title && a.artist == b.artist && a.album == b.album
            && a.totalMs == b.totalMs && a.remainingMs == b.remainingMs
    }
}

enum DACPError: LocalizedError {
    case badURL
    case http(Int)
    case bad(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Endereço inválido"
        case .http(let code): return "O computador respondeu com erro \(code)"
        case .bad(let what): return "Resposta inesperada (\(what))"
        }
    }
}

enum GroupKind: Hashable {
    case albums
    case artists
}

struct LibraryGroup: Identifiable, Hashable {
    let id: Int
    let persistent: UInt64
    let name: String
    let artist: String
    let year: Int
    let count: Int
    let kind: GroupKind
}

struct Speaker: Identifiable, Hashable {
    let id: UInt64
    var name: String
    var active: Bool
    var volume: Int

    var idText: String {
        id == 0 ? "0" : "0x" + String(id, radix: 16, uppercase: true)
    }
}

struct QueueItem: Identifiable, Hashable {
    let id: Int
    let title: String
    let artist: String
}

struct SearchResults {
    var artists: [LibraryGroup] = []
    var albums: [LibraryGroup] = []
    var songs: [RemoteTrack] = []
    var isEmpty: Bool { artists.isEmpty && albums.isEmpty && songs.isEmpty }
}
