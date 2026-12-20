import SwiftUI

extension View {
    func libraryDestinations() -> some View {
        self
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
            .navigationDestination(for: LibraryGroup.self) { GroupDetailView(group: $0) }
    }
}

// MARK: - Biblioteca

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    PlaylistsView()
                } label: {
                    Label("Playlists", systemImage: "music.note.list")
                }
                NavigationLink {
                    GroupListView(kind: .albums)
                } label: {
                    Label("Álbuns", systemImage: "square.stack")
                }
                NavigationLink {
                    GroupListView(kind: .artists)
                } label: {
                    Label("Artistas", systemImage: "music.mic")
                }
            }
            .navigationTitle("Biblioteca")
            .safeAreaInset(edge: .bottom) { MiniPlayer() }
            .libraryDestinations()
        }
    }
}

struct Thumb: View {
    @Environment(RemoteModel.self) private var model
    let group: LibraryGroup
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: group.kind == .albums ? "music.note" : "music.mic")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: group.kind == .albums ? 8 : 26))
        .task { image = await model.thumbnail(group) }
    }
}

struct GroupRow: View {
    let group: LibraryGroup

    var body: some View {
        HStack(spacing: 12) {
            Thumb(group: group)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .lineLimit(2)
                if group.kind == .albums && !group.artist.isEmpty {
                    Text(group.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if group.kind == .artists {
                    Text("\(group.count) músicas")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct GroupListView: View {
    @Environment(RemoteModel.self) private var model
    let kind: GroupKind
    @State private var groups: [LibraryGroup] = []
    @State private var loading = true
    @State private var search = ""

    private var visible: [LibraryGroup] {
        let q = search.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return groups }
        return groups.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            if loading {
                ProgressView()
            }
            ForEach(visible) { group in
                NavigationLink(value: group) {
                    GroupRow(group: group)
                }
            }
        }
        .navigationTitle(kind == .albums ? "Álbuns" : "Artistas")
        .searchable(text: $search)
        .task {
            groups = await model.groups(kind)
            loading = false
        }
    }
}

struct GroupDetailView: View {
    let group: LibraryGroup

    var body: some View {
        if group.kind == .albums {
            AlbumTracksView(group: group)
        } else {
            ArtistAlbumsView(group: group)
        }
    }
}

struct TrackRow: View {
    let track: RemoteTrack
    var showAlbum = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(track.name)
                .lineLimit(2)
            let detail = [track.artist, showAlbum ? track.album : ""].filter { !$0.isEmpty }.joined(separator: " · ")
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct AlbumTracksView: View {
    @Environment(RemoteModel.self) private var model
    let group: LibraryGroup
    @State private var tracks: [RemoteTrack] = []
    @State private var loading = true

    private var query: String { "('daap.songalbumid:\(group.persistent)')" }

    var body: some View {
        List {
            if loading {
                ProgressView()
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                TrackRow(track: track)
                    .onTapGesture { model.play(query: query, index: index) }
                    .contextMenu {
                        Button("Tocar a seguir", systemImage: "text.insert") {
                            model.enqueue(query: "('dmap.itemid:\(track.id)')", next: true)
                        }
                        Button("Adicionar ao fim da fila", systemImage: "text.append") {
                            model.enqueue(query: "('dmap.itemid:\(track.id)')", next: false)
                        }
                    }
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tocar") { model.play(query: query, index: 0) }
            }
        }
        .task {
            tracks = await model.songs(query: query)
            loading = false
        }
    }
}

struct ArtistAlbumsView: View {
    @Environment(RemoteModel.self) private var model
    let group: LibraryGroup
    @State private var albums: [LibraryGroup] = []
    @State private var loading = true

    private var query: String { "('daap.songartistid:\(group.persistent)')" }

    var body: some View {
        List {
            if loading {
                ProgressView()
            }
            ForEach(albums) { album in
                NavigationLink(value: album) {
                    GroupRow(group: album)
                }
            }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tocar tudo") { model.play(query: query, index: 0) }
            }
        }
        .task {
            albums = await model.groups(.albums, query: query)
            loading = false
        }
    }
}

// MARK: - Busca

struct SearchView: View {
    @Environment(RemoteModel.self) private var model
    @State private var text = ""
    @State private var results = SearchResults()
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    ProgressView()
                }
                if !results.artists.isEmpty {
                    Section("Artistas") {
                        ForEach(results.artists.prefix(5)) { group in
                            NavigationLink(value: group) { GroupRow(group: group) }
                        }
                    }
                }
                if !results.albums.isEmpty {
                    Section("Álbuns") {
                        ForEach(results.albums.prefix(8)) { group in
                            NavigationLink(value: group) { GroupRow(group: group) }
                        }
                    }
                }
                if !results.songs.isEmpty {
                    Section("Músicas") {
                        ForEach(results.songs.prefix(60)) { track in
                            TrackRow(track: track, showAlbum: true)
                                .onTapGesture { model.play(query: "('dmap.itemid:\(track.id)')", index: 0) }
                        }
                    }
                }
                if !searching && results.isEmpty && text.count >= 2 {
                    Text("Nada encontrado.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Buscar")
            .searchable(text: $text, prompt: "Músicas, álbuns e artistas")
            .safeAreaInset(edge: .bottom) { MiniPlayer() }
            .libraryDestinations()
            .task(id: text) {
                let term = text.trimmingCharacters(in: .whitespaces)
                if term.count < 2 {
                    results = SearchResults()
                    searching = false
                    return
                }
                searching = true
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
                let found = await model.search(term)
                if Task.isCancelled { return }
                results = found
                searching = false
            }
        }
    }
}

// MARK: - AirPlay

struct SpeakersView: View {
    @Environment(RemoteModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.speakers) { speaker in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(speaker.name, isOn: Binding(
                                get: { speaker.active },
                                set: { model.setSpeaker(speaker, active: $0) }
                            ))
                            Slider(
                                value: Binding(
                                    get: { Double(speaker.volume) },
                                    set: { model.setSpeakerVolumeLocal(speaker, Int($0)) }
                                ),
                                in: 0...100
                            ) { editing in
                                if !editing { model.commitSpeakerVolume(speaker) }
                            }
                            .disabled(model.volumeLocked || !speaker.active)
                        }
                        .padding(.vertical, 4)
                    }
                    if model.speakers.isEmpty {
                        Text("Nenhum alto-falante AirPlay encontrado.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(model.volumeLocked ? "O volume está travado. Destrave o cadeado na tela Tocando para mudar o volume de cada caixa." : "")
                }
            }
            .navigationTitle("AirPlay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(model.volumeLocked ? "Destravar volume" : "Travar volume") {
                        model.volumeLocked.toggle()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fechar") { dismiss() }
                }
            }
            .task { await model.loadSpeakers() }
            .refreshable { await model.loadSpeakers() }
        }
    }
}

// MARK: - Up Next

struct QueueView: View {
    @Environment(RemoteModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.queue.isEmpty {
                    Text("A fila está vazia, ou o computador não enviou a fila.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.queue) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .lineLimit(2)
                        if !item.artist.isEmpty {
                            Text(item.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fechar") { dismiss() }
                }
            }
            .task { await model.loadQueue() }
            .refreshable { await model.loadQueue() }
        }
    }
}
