import SwiftUI

// MARK: - Biblioteca de apresentações (tela inicial)

private enum SortMode: String, CaseIterable, Identifiable {
    case recent = "Mais recente"
    case name = "Nome"
    var id: String { rawValue }
}

struct PresentationsHomeView: View {
    @Environment(DeckStore.self) private var store
    @Environment(PresenterModel.self) private var presenter
    @Environment(AudioEngine.self) private var audio
    @Environment(LyricsStore.self) private var lyrics

    @State private var path: [UUID] = []
    @State private var showNew = false
    @State private var newName = ""
    @State private var renameID: UUID?
    @State private var renameText = ""
    @State private var deleteID: UUID?
    @State private var searchText = ""
    @State private var sortMode: SortMode = .recent
    @State private var presenting = false
    @State private var exported: ExportedFile?
    @State private var importingBackup = false
    @State private var busy = false
    @State private var backupMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 22)]

    private var visibleDecks: [Deck] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = query.isEmpty
            ? store.decks
            : store.decks.filter { $0.name.localizedCaseInsensitiveContains(query) }
        switch sortMode {
        case .recent: return filtered.sorted { $0.updated > $1.updated }
        case .name: return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private var lastUsed: Deck? {
        store.decks.max { $0.updated < $1.updated }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    searchBar

                    if searchText.isEmpty, let last = lastUsed {
                        continueStrip(last)
                    }

                    LazyVGrid(columns: columns, spacing: 26) {
                        if searchText.isEmpty {
                            newDeckCard
                        }
                        ForEach(visibleDecks) { deck in
                            DeckCard(deck: deck) { present(deck) }
                                .onTapGesture { path.append(deck.id) }
                                .contextMenu {
                                    Button("Apresentar", systemImage: "play.fill") { present(deck) }
                                        .disabled(deck.slides.isEmpty)
                                    Button("Renomear", systemImage: "pencil") {
                                        renameText = deck.name
                                        renameID = deck.id
                                    }
                                    Button("Duplicar", systemImage: "plus.square.on.square") {
                                        store.duplicateDeck(deck.id)
                                    }
                                    Button("Exportar backup", systemImage: "square.and.arrow.up") {
                                        exportBackup(decks: [deck], songs: [], name: deck.name)
                                    }
                                    Button("Excluir", systemImage: "trash", role: .destructive) {
                                        deleteID = deck.id
                                    }
                                }
                        }
                    }

                    if !searchText.isEmpty && visibleDecks.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.top, 20)
                    }
                }
                .padding(24)
            }
            .toolbar(.hidden, for: .navigationBar)
            .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { importBackup(urls) }
            }
            .sheet(item: $exported) { file in
                ShareSheet(url: file.url)
            }
            .overlay {
                if busy {
                    ZStack {
                        Color.black.opacity(0.5).ignoresSafeArea()
                        ProgressView("Aguarde…")
                            .padding(24)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .alert(
                "Backup",
                isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(backupMessage ?? "")
            }
            .navigationDestination(for: UUID.self) { id in
                DeckEditorView(deckID: id)
                    .toolbar(.hidden, for: .tabBar)
            }
            .fullScreenCover(isPresented: $presenting) {
                PresenterView()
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

    // MARK: Backup

    private func exportBackup(decks: [Deck], songs: [Song], name: String) {
        store.saveNow()
        busy = true
        Task {
            let result: Result<URL, Error> = await Task.detached {
                Result { try Backup.export(decks: decks, songs: songs, fileName: name) }
            }.value
            busy = false
            switch result {
            case .success(let url): exported = ExportedFile(url: url)
            case .failure(let error): backupMessage = error.localizedDescription
            }
        }
    }

    private func importBackup(_ urls: [URL]) {
        busy = true
        Task {
            var decksAdded = 0
            var songsAdded = 0
            var problem: String?
            for url in urls {
                let result: Result<ImportResult, Error> = await Task.detached {
                    Result { try Backup.importFile(url) }
                }.value
                switch result {
                case .success(let imported):
                    store.append(imported.decks)
                    lyrics.merge(imported.songs)
                    decksAdded += imported.decks.count
                    songsAdded += imported.songs.count
                case .failure(let error):
                    problem = error.localizedDescription
                }
            }
            busy = false
            if let problem, decksAdded == 0, songsAdded == 0 {
                backupMessage = problem
            } else {
                var text = "\(decksAdded) apresentação(ões) importada(s)"
                if songsAdded > 0 { text += " e \(songsAdded) letra(s)" }
                backupMessage = text + "."
            }
        }
    }

    // MARK: Partes da tela

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Apresentações")
                    .font(.largeTitle.bold())
                Text(Date.now.formatted(
                    .dateTime.weekday(.wide).day().month(.wide)
                        .locale(Locale(identifier: "pt_BR"))
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Exportar tudo (backup)", systemImage: "square.and.arrow.up") {
                    exportBackup(decks: store.decks, songs: lyrics.songs, name: "Apresenta - backup completo")
                }
                .disabled(store.decks.isEmpty && lyrics.songs.isEmpty)
                Button("Importar backup…", systemImage: "square.and.arrow.down") {
                    importingBackup = true
                }
            } label: {
                Image(systemName: "externaldrive.badge.icloud")
                    .font(.title2)
                    .padding(.trailing, 8)
            }
            .accessibilityLabel("Backup")
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Buscar apresentação", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Menu {
                Picker("Ordem", selection: $sortMode) {
                    ForEach(SortMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
            } label: {
                Label(sortMode.rawValue, systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func continueStrip(_ deck: Deck) -> some View {
        HStack(spacing: 14) {
            SlideView(slide: deck.slides.first, thumbnail: true)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(width: 110)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.12)))

            VStack(alignment: .leading, spacing: 2) {
                Text("Continuar de onde parou")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(deck.name)
                    .font(.headline)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            Button {
                path.append(deck.id)
            } label: {
                Label("Abrir", systemImage: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var newDeckCard: some View {
        Button {
            newName = ""
            showNew = true
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    VStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 34))
                        Text("Nova apresentação")
                            .font(.headline)
                    }
                    .foregroundStyle(Color.accentColor)
                }
                .aspectRatio(16 / 9, contentMode: .fit)

                Text(" ").font(.headline)
                Text(" ").font(.caption)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Ações

    private func present(_ deck: Deck) {
        guard !deck.slides.isEmpty else { return }
        store.saveNow()
        presenter.start(deck, at: 0)
        audio.load(deck.tracks)
        presenting = true
    }
}

// MARK: - Cartão de uma apresentação

struct DeckCard: View {
    let deck: Deck
    var onPlay: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SlideView(slide: deck.slides.first, thumbnail: true)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12)))
                .overlay(alignment: .bottomTrailing) {
                    if !deck.slides.isEmpty {
                        Button(action: onPlay) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: 44, height: 44)
                                .background(.white.opacity(0.92), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Apresentar \(deck.name)")
                        .padding(10)
                    }
                }
            Text(deck.name)
                .font(.headline)
                .lineLimit(1)
            Text("\(deck.slides.count) itens de mídia · \(deck.tracks.count) músicas")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
