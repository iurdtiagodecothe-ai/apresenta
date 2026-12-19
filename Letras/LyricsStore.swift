import Foundation
import Observation

// MARK: - Biblioteca de letras (hinos, louvores, poemas)
// O app não traz letras prontas: o usuário escreve, cola ou importa um .txt.

struct Song: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var text: String
    var updated = Date()
}

@MainActor @Observable
final class LyricsStore {
    static let shared = LyricsStore()

    var songs: [Song] = []

    @ObservationIgnored private let fileURL = URL.documentsDirectory.appending(path: "songs.json")

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Song].self, from: data) {
            songs = saved
        }
    }

    func save(_ song: Song) {
        var s = song
        s.updated = Date()
        if let i = songs.firstIndex(where: { $0.id == s.id }) {
            songs[i] = s
        } else {
            songs.append(s)
        }
        persist()
    }

    func delete(_ id: UUID) {
        songs.removeAll { $0.id == id }
        persist()
    }

    func replaceAll(with newSongs: [Song]) {
        songs = newSongs
        persist()
    }

    func merge(_ newSongs: [Song]) {
        for s in newSongs where !songs.contains(where: { $0.id == s.id }) {
            songs.append(s)
        }
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(songs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Erro ao salvar letras: \(error)")
        }
    }

    /// Divide a letra em slides: cada bloco separado por linha em branco
    /// vira um slide; blocos longos são quebrados em grupos de linhas.
    static func slides(for song: Song, linesPerSlide: Int, withTitle: Bool) -> [Slide] {
        let normalised = song.text.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalised
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var result: [Slide] = []
        if withTitle {
            result.append(Slide(text: song.title))
        }
        let size = max(1, linesPerSlide)
        for block in blocks {
            let lines = block.components(separatedBy: "\n")
            var i = 0
            while i < lines.count {
                let end = min(lines.count, i + size)
                result.append(Slide(text: lines[i..<end].joined(separator: "\n")))
                i = end
            }
        }
        return result
    }
}
