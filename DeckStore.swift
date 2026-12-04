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
