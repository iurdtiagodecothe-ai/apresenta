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

    var afterNextSlide: Slide? {
        slides.indices.contains(index + 2) ? slides[index + 2] : nil
    }

    func start(_ deck: Deck, at startIndex: Int = 0) {
        self.deck = deck
        index = deck.slides.indices.contains(startIndex) ? startIndex : 0
        isBlack = false
        startedAt = Date()
        VideoController.shared.prepare(currentSlide)
    }

    func stop() {
        deck = nil
        isBlack = false
        VideoController.shared.prepare(nil)
    }

    func toggleBlack() {
        isBlack.toggle()
        if isBlack { VideoController.shared.pause() }
    }

    func next() {
        if index < slides.count - 1 {
            index += 1
            VideoController.shared.prepare(currentSlide)
        }
    }

    /// Vai direto para um item (toque na lista de miniaturas).
    func go(to newIndex: Int) {
        guard slides.indices.contains(newIndex), newIndex != index else { return }
        index = newIndex
        VideoController.shared.prepare(currentSlide)
    }

    func previous() {
        if index > 0 {
            index -= 1
            VideoController.shared.prepare(currentSlide)
        }
    }
}
