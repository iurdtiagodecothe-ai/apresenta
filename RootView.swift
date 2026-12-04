import SwiftUI

// MARK: - Biblioteca de apresentações

struct RootView: View {
    @Environment(DeckStore.self) private var store

    @State private var path: [UUID] = []
    @State private var showNew = false
    @State private var newName = ""
    @State private var renameID: UUID?
    @State private var renameText = ""
    @State private var deleteID: UUID?

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 20)]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if store.decks.isEmpty {
                    ContentUnavailableView(
                        "Nenhuma apresentação",
                        systemImage: "rectangle.on.rectangle",
                        description: Text("Toque em + para criar a primeira.")
                    )
                    .padding(.top, 80)
                }
                LazyVGrid(columns: columns, spacing: 24) {
                    ForEach(store.decks.sorted { $0.updated > $1.updated }) { deck in
                        NavigationLink(value: deck.id) {
                            DeckCard(deck: deck)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Renomear", systemImage: "pencil") {
                                renameText = deck.name
                                renameID = deck.id
                            }
                            Button("Excluir", systemImage: "trash", role: .destructive) {
                                deleteID = deck.id
                            }
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Apresentações")
            .toolbar {
                Button {
                    newName = ""
                    showNew = true
                } label: {
                    Label("Nova apresentação", systemImage: "plus")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                DeckEditorView(deckID: id)
            }
            .alert("Nova apresentação", isPresented: $showNew) {
                TextField("Nome", text: $newName)
                Button("Criar") {
                    let id = store.addDeck(named: newName)
                    path.append(id)
                }
                Button("Cancelar", role: .cancel) {}
            }
            .alert(
                "Renomear",
                isPresented: Binding(get: { renameID != nil }, set: { if !$0 { renameID = nil } })
            ) {
                TextField("Nome", text: $renameText)
                Button("Salvar") {
                    if let id = renameID { store.rename(id, to: renameText) }
                    renameID = nil
                }
                Button("Cancelar", role: .cancel) { renameID = nil }
            }
            .alert(
                "Excluir apresentação?",
                isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } })
            ) {
                Button("Excluir", role: .destructive) {
                    if let id = deleteID { store.deleteDeck(id) }
                    deleteID = nil
                }
                Button("Cancelar", role: .cancel) { deleteID = nil }
            } message: {
                Text("As imagens e músicas desta apresentação também serão apagadas do app.")
            }
        }
    }
}

struct DeckCard: View {
    let deck: Deck

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SlideView(slide: deck.slides.first, thumbnail: true)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12)))
            Text(deck.name)
                .font(.headline)
                .lineLimit(1)
            Text("\(deck.slides.count) itens de mídia · \(deck.tracks.count) músicas")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
