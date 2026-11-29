import Foundation
import Observation

/// Estado da apresentação em andamento. É compartilhado entre
/// a tela do iPad (modo apresentador) e a janela da TV.
@MainActor @Observable
final class PresenterModel {
    static let shared = PresenterModel()

    var deck: Deck?
    var index = 0
    var isBlack = false
    var externalConnected = false
    var startedAt = Date()

    private init() {}

    var slides: [Slide] { deck?.slides ?? [] }

    var currentSlide: Slide? {
        slides.indices.contains(index) ? slides[index] : nil
    }

    var nextSlide: Slide? {
        slides.indices.contains(index + 1) ? slides[index + 1] : nil
    }

    func start(_ deck: Deck, at startIndex: Int = 0) {
        self.deck = deck
        index = deck.slides.indices.contains(startIndex) ? startIndex : 0
        isBlack = false
        startedAt = Date()
    }

    func stop() {
        deck = nil
        isBlack = false
    }

    func next() {
        if index < slides.count - 1 { index += 1 }
    }

    func previous() {
        if index > 0 { index -= 1 }
    }
}
