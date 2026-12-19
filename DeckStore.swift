import Foundation
import Observation

/// Guarda todas as apresentações em Documents/decks.json
@MainActor @Observable
final class DeckStore {
    static let shared = DeckStore()

    var decks: [Deck] = []

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL = URL.documentsDirectory.appending(path: "decks.json")

    private init() {
        load()
    }

    func deck(_ id: UUID) -> Deck? {
        decks.first { $0.id == id }
    }

    @discardableResult
    func addDeck(named name: String) -> UUID {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let deck = Deck(name: clean.isEmpty ? "Nova apresentação" : clean)
        decks.append(deck)
        scheduleSave()
        return deck.id
    }

    func rename(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        mutate(id) { $0.name = clean }
    }

    /// Cria uma cópia completa (os arquivos de mídia também são copiados,
    /// para que apagar uma apresentação não afete a outra).
    @discardableResult
    func duplicateDeck(_ id: UUID) -> UUID? {
        guard let original = deck(id) else { return nil }

        func copyFile(_ name: String?) -> String? {
            guard let name else { return nil }
            let ext = (name as NSString).pathExtension
            let newName = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
            do {
                try FileManager.default.copyItem(at: Media.url(name), to: Media.url(newName))
                return newName
            } catch {
                return nil
            }
        }

        var copy = Deck(name: original.name + " (cópia)")
        copy.slides = original.slides.map { slide in
            var s = slide
            s.id = UUID()
            s.imageFile = copyFile(slide.imageFile)
            s.videoFile = copyFile(slide.videoFile)
            s.posterFile = copyFile(slide.posterFile)
            return s
        }
        copy.tracks = original.tracks.compactMap { track in
            guard let f = copyFile(track.file) else { return nil }
            var t = track
            t.id = UUID()
            t.file = f
            return t
        }
        decks.append(copy)
        scheduleSave()
        return copy.id
    }

    /// Acrescenta apresentações vindas de um backup.
    func append(_ imported: [Deck]) {
        decks.append(contentsOf: imported)
        scheduleSave()
    }

    func deleteDeck(_ id: UUID) {
        guard let deck = deck(id) else { return }
        for slide in deck.slides {
            for f in [slide.imageFile, slide.videoFile, slide.posterFile].compactMap({ $0 }) {
                try? FileManager.default.removeItem(at: Media.url(f))
            }
        }
        for track in deck.tracks {
            try? FileManager.default.removeItem(at: Media.url(track.file))
        }
        decks.removeAll { $0.id == id }
        scheduleSave()
    }

    func mutate(_ id: UUID, _ change: (inout Deck) -> Void) {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { return }
        change(&decks[i])
        decks[i].updated = Date()
        scheduleSave()
    }

    func mutateSlide(_ deckID: UUID, _ slideID: UUID, _ change: (inout Slide) -> Void) {
        mutate(deckID) { deck in
            guard let j = deck.slides.firstIndex(where: { $0.id == slideID }) else { return }
            change(&deck.slides[j])
        }
    }

    // MARK: Persistência

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        do {
            let data = try JSONEncoder().encode(decks)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Erro ao salvar: \(error)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([Deck].self, from: data) else { return }
        decks = saved
    }
}
