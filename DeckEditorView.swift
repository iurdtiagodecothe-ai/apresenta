import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Editor: mídia (fotos, vídeos, slides) à esquerda, item + notas à direita

/// Vídeo escolhido na galeria: copia o arquivo para dentro do app.
struct PickedMovie: Transferable {
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(Media.url(movie.fileName))
        } importing: { received in
            guard let name = Media.copyIn(received.file) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return PickedMovie(fileName: name)
        }
    }
}

@MainActor
struct DeckEditorView: View {
    let deckID: UUID

    @Environment(DeckStore.self) private var store
    @Environment(PresenterModel.self) private var presenter
    @Environment(AudioEngine.self) private var audio

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var phoneTab = 0   // iPhone: 0 = lista, 1 = editar
    @State private var selectedID: UUID?
    @State private var editMode: EditMode = .inactive
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var replaceItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showPlaylist = false
    @State private var showBible = false
    @State private var showLyrics = false
    @State private var presenting = false
    @State private var importing = false

    var body: some View {
        Group {
            if let deck = store.deck(deckID) {
                content(deck)
            } else {
                ContentUnavailableView("Apresentação não encontrada", systemImage: "questionmark.folder")
            }
        }
    }

    // MARK: Layout principal

    private func content(_ deck: Deck) -> some View {
        Group {
            if sizeClass == .compact {
                compactBody(deck)
            } else {
                HStack(spacing: 0) {
                    sidebar(deck)
                        .frame(width: 320)
                    Divider()
                    VStack(spacing: 0) {
                        actionBar(deck)
                            .padding(14)
                        Divider()
                        detail(deck)
                    }
                }
            }
        }
        .navigationTitle(deck.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    startPresenting(deck)
                } label: {
                    Label("Apresentar", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(deck.slides.isEmpty)
            }
        }
        .sheet(isPresented: $showBible) {
            BibleView { slides in addSlides(slides) }
        }
        .sheet(isPresented: $showLyrics) {
            LyricsView { slides in addSlides(slides) }
        }
        .sheet(isPresented: $showPlaylist) {
            PlaylistEditorView(deckID: deckID)
        }
        .fullScreenCover(isPresented: $presenting) {
            PresenterView()
        }
        .fileImporter(
            isPresented: $showFiles,
            allowedContentTypes: [.image, .pdf, .movie],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else { return }
            Task { await importFiles(urls) }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await importPhotos(items) }
        }
        .onChange(of: replaceItem) { _, item in
            guard let item else { return }
            Task { await replaceImage(item, in: deck) }
        }
        .onAppear {
            if selectedID == nil { selectedID = deck.slides.first?.id }
        }
        .overlay {
            if importing {
                ProgressView("Importando…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    // MARK: iPhone: uma coluna só, com abas Lista / Editar

    private var listSelection: Binding<UUID?> {
        Binding(
            get: { selectedID },
            set: { newValue in
                selectedID = newValue
                if sizeClass == .compact, newValue != nil, !editMode.isEditing { phoneTab = 1 }
            }
        )
    }

    private func compactBody(_ deck: Deck) -> some View {
        VStack(spacing: 0) {
            Picker("Tela", selection: $phoneTab) {
                Text("Lista").tag(0)
                Text("Editar").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if phoneTab == 0 {
                sidebar(deck)
            } else {
                detail(deck)
            }
        }
    }

    // MARK: Barra lateral (lista de slides)

    private func sidebar(_ deck: Deck) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(deck.slides.count) itens de mídia")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(editMode.isEditing ? "OK" : "Ordenar") {
                    editMode = editMode.isEditing ? .inactive : .active
                }
                .font(.subheadline)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            List(selection: listSelection) {
                ForEach(Array(deck.slides.enumerated()), id: \.element.id) { i, slide in
                    HStack(spacing: 8) {
                        Text("\(i + 1)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 22)
                        SlideView(slide: slide, thumbnail: true)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.15)))
                    }
                    .tag(slide.id)
                    .contextMenu {
                        Button("Duplicar", systemImage: "plus.square.on.square") {
                            duplicate(slide, in: deck)
                        }
                        Button("Excluir", systemImage: "trash", role: .destructive) {
                            store.mutate(deckID) { d in d.slides.removeAll { $0.id == slide.id } }
                        }
                    }
                }
                .onMove { source, destination in
                    store.mutate(deckID) { $0.slides.move(fromOffsets: source, toOffset: destination) }
                }
                .onDelete { offsets in
                    store.mutate(deckID) { $0.slides.remove(atOffsets: offsets) }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, $editMode)

            if sizeClass == .compact {
                Divider()
                actionBar(deck)
                    .padding(12)
            }
        }
    }

    /// Botões de adicionar (fotos/vídeos, arquivos/PDF, texto) e a playlist de música.
    private func actionBar(_ deck: Deck) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 150 : 220), spacing: 10)],
            spacing: 10
        ) {
            PhotosPicker(selection: $photoItems, matching: .any(of: [.images, .videos])) {
                actionTile("Fotos e vídeos", icon: "photo.on.rectangle.angled", tint: .blue)
            }
            .buttonStyle(.plain)

            Button {
                showFiles = true
            } label: {
                actionTile("Arquivos e PDF", icon: "folder.fill", tint: .orange)
            }
            .buttonStyle(.plain)

            Button {
                addSlide(Slide(text: "Novo texto"))
            } label: {
                actionTile("Texto", icon: "textformat", tint: .green)
            }
            .buttonStyle(.plain)

            Button {
                showPlaylist = true
            } label: {
                actionTile("Música (\(deck.tracks.count))", icon: "music.note.list", tint: .pink)
            }
            .buttonStyle(.plain)

            Button {
                showBible = true
            } label: {
                actionTile("Bíblia", icon: "book.fill", tint: .brown)
            }
            .buttonStyle(.plain)

            Button {
                showLyrics = true
            } label: {
                actionTile("Letras", icon: "music.quarternote.3", tint: .purple)
            }
            .buttonStyle(.plain)
        }
    }

    /// Botão em formato de cartão: ícone redondo à esquerda, nome ao lado.
    private func actionTile(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.2))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// Chave em formato de pílula, para as opções do vídeo.
    private func pillToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground), in: Capsule())
    }

    // MARK: Detalhe (slide selecionado)

    @ViewBuilder
    private func detail(_ deck: Deck) -> some View {
        if let slide = deck.slides.first(where: { $0.id == selectedID }) ?? deck.slides.first {
            if sizeClass == .compact {
                ScrollView { detailContent(slide) }
            } else {
                detailContent(slide)   // iPad: usa a tela toda, sem rolar
            }
        } else {
            ContentUnavailableView(
                "Nenhuma mídia",
                systemImage: "photo.on.rectangle.angled",
                description: Text("Adicione fotos, vídeos, um PDF (exportado do Keynote ou PowerPoint) ou um slide de texto. Tudo fica na mesma lista.")
            )
        }
    }

    private func detailContent(_ slide: Slide) -> some View {
        let compact = sizeClass == .compact
        return VStack(alignment: .leading, spacing: 14) {
            SlideView(slide: slide)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.15)))
                .frame(maxWidth: .infinity, maxHeight: compact ? 340 : .infinity)

            if slide.isVideo {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Opções do vídeo", systemImage: "film")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: compact ? 150 : 210), spacing: 10)],
                        alignment: .leading,
                        spacing: 10
                    ) {
                        pillToggle("Repetir", isOn: flag(slide, \.videoLoop))
                        pillToggle("Sem som", isOn: flag(slide, \.videoMuted))
                        pillToggle("Iniciar sozinho", isOn: flag(slide, \.videoAutoplay))
                        pillToggle("Preencher tela", isOn: binding(slide, \.fillScreen))
                    }
                }
            } else {
                // Slide só de texto: aqui se escreve o texto que aparece na tela
                if slide.imageFile == nil {
                    TextField("Digite o texto do slide", text: binding(slide, \.text), axis: .vertical)
                        .lineLimit(2...5)
                        .font(.title3)
                        .textFieldStyle(.roundedBorder)
                }

                AdaptiveStack(compact: compact, spacing: 12) {
                    PhotosPicker(selection: $replaceItem, matching: .images) {
                        Label(slide.imageFile == nil ? "Escolher imagem" : "Trocar imagem",
                              systemImage: "photo")
                    }
                    .buttonStyle(.bordered)

                    if slide.imageFile != nil {
                        Button(role: .destructive) {
                            store.mutateSlide(deckID, slide.id) { $0.imageFile = nil }
                        } label: {
                            Label("Remover imagem", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.bordered)

                        Toggle("Preencher tela", isOn: binding(slide, \.fillScreen))
                            .fixedSize()
                    }
                    Spacer()
                }
            }
        }
        .padding(compact ? 12 : 20)
    }

    private func flag(_ slide: Slide, _ keyPath: WritableKeyPath<Slide, Bool?>) -> Binding<Bool> {
        Binding(
            get: { slide[keyPath: keyPath] ?? false },
            set: { newValue in
                store.mutateSlide(deckID, slide.id) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func binding<T>(_ slide: Slide, _ keyPath: WritableKeyPath<Slide, T>) -> Binding<T> {
        Binding(
            get: { slide[keyPath: keyPath] },
            set: { newValue in
                store.mutateSlide(deckID, slide.id) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    // MARK: Ações

    private func startPresenting(_ deck: Deck) {
        store.saveNow()
        let startIndex = deck.slides.firstIndex { $0.id == selectedID } ?? 0
        presenter.start(deck, at: startIndex)
        audio.load(deck.tracks)
        presenting = true
    }

    private func addSlides(_ slides: [Slide]) {
        guard !slides.isEmpty else { return }
        store.mutate(deckID) { $0.slides.append(contentsOf: slides) }
        selectedID = slides.first?.id
    }

    private func addSlide(_ slide: Slide) {
        store.mutate(deckID) { $0.slides.append(slide) }
        selectedID = slide.id
    }

    private func duplicate(_ slide: Slide, in deck: Deck) {
        var copy = slide
        copy.id = UUID()
        store.mutate(deckID) { d in
            if let i = d.slides.firstIndex(where: { $0.id == slide.id }) {
                d.slides.insert(copy, at: i + 1)
            } else {
                d.slides.append(copy)
            }
        }
        selectedID = copy.id
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        importing = true
        defer {
            importing = false
            photoItems = []
        }
        for item in items {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                    await addVideo(file: movie.fileName)
                }
            } else if let data = try? await item.loadTransferable(type: Data.self) {
                let file = await Task.detached(priority: .userInitiated) { ImageStore.save(data) }.value
                if let file { addSlide(Slide(imageFile: file)) }
            }
        }
    }

    private func addVideo(file: String) async {
        let poster = await Task.detached(priority: .userInitiated) {
            await ImageStore.poster(forVideo: file)
        }.value
        addSlide(Slide(videoFile: file, posterFile: poster))
    }

    private func replaceImage(_ item: PhotosPickerItem, in deck: Deck) async {
        importing = true
        defer {
            importing = false
            replaceItem = nil
        }
        let target = deck.slides.first(where: { $0.id == selectedID }) ?? deck.slides.first
        guard let target,
              let data = try? await item.loadTransferable(type: Data.self) else { return }
        let file = await Task.detached(priority: .userInitiated) { ImageStore.save(data) }.value
        if let file {
            store.mutateSlide(deckID, target.id) { $0.imageFile = file }
        }
    }

    private func importFiles(_ urls: [URL]) async {
        importing = true
        defer { importing = false }
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true {
                let name = await Task.detached(priority: .userInitiated) { Media.copyIn(url) }.value
                if let name { await addVideo(file: name) }
            } else if url.pathExtension.lowercased() == "pdf" {
                let files = await Task.detached(priority: .userInitiated) { ImageStore.importPDF(url) }.value
                for file in files { addSlide(Slide(imageFile: file)) }
            } else if let data = try? Data(contentsOf: url) {
                let file = await Task.detached(priority: .userInitiated) { ImageStore.save(data) }.value
                if let file { addSlide(Slide(imageFile: file)) }
            }
        }
    }
}

// MARK: - Editor da playlist de fundo

struct PlaylistEditorView: View {
    let deckID: UUID

    @Environment(DeckStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false

    var body: some View {
        NavigationStack {
            let tracks = store.deck(deckID)?.tracks ?? []
            List {
                if tracks.isEmpty {
                    Text("Adicione músicas de fundo (arquivos MP3, M4A, WAV…). Elas tocam sem interferir na imagem da TV.")
                        .foregroundStyle(.secondary)
                }
                ForEach(tracks) { track in
                    Label(track.name, systemImage: "music.note")
                }
                .onMove { source, destination in
                    store.mutate(deckID) { $0.tracks.move(fromOffsets: source, toOffset: destination) }
                }
                .onDelete { offsets in
                    store.mutate(deckID) { $0.tracks.remove(atOffsets: offsets) }
                }
            }
            .navigationTitle("Playlist de fundo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        importing = true
                    } label: {
                        Label("Adicionar", systemImage: "plus")
                    }
                    Button("Concluir") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                guard case .success(let urls) = result else { return }
                addTracks(urls)
            }
        }
    }

    private func addTracks(_ urls: [URL]) {
        for url in urls {
            guard let track = Media.importAudio(url) else { continue }
            store.mutate(deckID) { $0.tracks.append(track) }
        }
    }
}


/// Lado a lado no iPad; um embaixo do outro no iPhone.
struct AdaptiveStack<Content: View>: View {
    let compact: Bool
    let spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: spacing) { content }
        } else {
            HStack(spacing: spacing) { content }
        }
    }
}
