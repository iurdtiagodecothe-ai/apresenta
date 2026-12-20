import SwiftUI

// MARK: - Volume com trava

struct VolumeRow: View {
    @Environment(RemoteModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.volumeLocked.toggle()
            } label: {
                Image(systemName: model.volumeLocked ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(model.volumeLocked ? Color.orange : Color.secondary)
                    .frame(width: 28)
            }
            Image(systemName: "speaker.fill")
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { Double(model.volume) },
                    set: { model.volume = Int($0) }
                ),
                in: 0...100
            ) { editing in
                if !editing { model.commitVolume() }
            }
            .disabled(model.volumeLocked)
            Image(systemName: "speaker.wave.3.fill")
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Mini player

struct MiniPlayer: View {
    @Environment(RemoteModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.status.title.isEmpty ? "Nada tocando" : model.status.title)
                        .font(.headline)
                        .lineLimit(1)
                    if !model.status.artist.isEmpty {
                        Text(model.status.artist)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button { model.previous() } label: { Image(systemName: "backward.fill") }
                Button { model.playPause() } label: {
                    Image(systemName: model.status.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title)
                        .frame(width: 34)
                }
                Button { model.next() } label: { Image(systemName: "forward.fill") }
            }
            .font(.title2)
            VolumeRow()
        }
        .padding(14)
        .background(.ultraThinMaterial)
    }
}

// MARK: - Modo Culto (tela principal)

struct CultoView: View {
    @Environment(RemoteModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    private var pinnedLists: [Playlist] {
        model.pinned.compactMap { id in model.playlists.first { $0.persistent == id } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if pinnedLists.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "star")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("Nenhuma playlist fixada ainda.")
                                .font(.headline)
                            Text("Abra a aba Playlists e toque na estrela para colocar aqui os botões grandes do culto.")
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(pinnedLists) { playlist in
                                Button {
                                    model.play(playlist)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Image(systemName: "music.note.list")
                                            .font(.title2)
                                            .foregroundStyle(.tint)
                                        Spacer(minLength: 0)
                                        Text(playlist.name)
                                            .font(.headline)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(3)
                                        Text("\(playlist.count) músicas")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
                                    .padding(14)
                                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Culto")
            .safeAreaInset(edge: .bottom) { MiniPlayer() }
        }
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @Environment(RemoteModel.self) private var model
    @State private var search = ""

    private var visible: [Playlist] {
        let q = search.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return model.playlists }
        return model.playlists.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List(visible) { playlist in
            NavigationLink(value: playlist) {
                HStack {
                    Button {
                        model.togglePin(playlist)
                    } label: {
                        Image(systemName: model.isPinned(playlist) ? "star.fill" : "star")
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.borderless)
                    VStack(alignment: .leading) {
                        Text(playlist.name)
                        Text("\(playlist.count) itens")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Playlists")
        .searchable(text: $search)
        .refreshable { await model.reloadPlaylists() }
    }
}

struct PlaylistDetailView: View {
    @Environment(RemoteModel.self) private var model
    let playlist: Playlist
    @State private var tracks: [RemoteTrack] = []
    @State private var loading = true

    var body: some View {
        List {
            if loading {
                ProgressView()
            }
            ForEach(tracks) { track in
                Button {
                    model.play(playlist, from: track)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name)
                        if !track.artist.isEmpty {
                            Text(track.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tocar") { model.play(playlist) }
            }
        }
        .task {
            tracks = await model.tracks(in: playlist)
            loading = false
        }
    }
}

// MARK: - Tocando agora

struct NowPlayingView: View {
    @Environment(RemoteModel.self) private var model
    @State private var scrub: Double?
    @State private var showSpeakers = false
    @State private var showQueue = false

    private func clock(_ ms: Double) -> String {
        let total = max(0, Int(ms / 1000))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            Group {
                if let art = model.artwork {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 80))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemBackground))
                }
            }
            .frame(maxWidth: 300, maxHeight: 300)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            VStack(spacing: 4) {
                Text(model.status.title.isEmpty ? "Nada tocando" : model.status.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if !model.status.artist.isEmpty {
                    Text(model.status.artist)
                        .foregroundStyle(.secondary)
                }
                if !model.status.album.isEmpty {
                    Text(model.status.album)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let total = Double(max(model.status.totalMs, 1))
                let position = scrub ?? model.position(at: context.date)
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { min(position, total) },
                            set: { scrub = $0 }
                        ),
                        in: 0...total
                    ) { editing in
                        if !editing, let target = scrub {
                            model.seek(ms: Int(target))
                            scrub = nil
                        }
                    }
                    HStack {
                        Text(clock(position))
                        Spacer()
                        Text("-" + clock(total - position))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 34) {
                Button { model.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(model.status.shuffle ? Color.accentColor : Color.secondary)
                }
                Button { model.previous() } label: { Image(systemName: "backward.fill").font(.title) }
                Button { model.playPause() } label: {
                    Image(systemName: model.status.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 44))
                        .frame(width: 56)
                }
                Button { model.next() } label: { Image(systemName: "forward.fill").font(.title) }
                Button { model.cycleRepeat() } label: {
                    Image(systemName: model.status.repeatMode == 1 ? "repeat.1" : "repeat")
                        .foregroundStyle(model.status.repeatMode == 0 ? Color.secondary : Color.accentColor)
                }
            }
            .font(.title2)

            VolumeRow()

            HStack {
                Button { showSpeakers = true } label: {
                    Label("AirPlay", systemImage: "airplayaudio")
                }
                Spacer()
                Button { showQueue = true } label: {
                    Label("Up Next", systemImage: "list.bullet")
                }
            }
            .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(24)
        .sheet(isPresented: $showSpeakers) { SpeakersView() }
        .sheet(isPresented: $showQueue) { QueueView() }
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @Environment(RemoteModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section("Conexão") {
                    LabeledContent("Biblioteca", value: model.libraryName)
                    Button("Parear outro computador", role: .destructive) {
                        model.forgetAndPair()
                    }
                }
                Section("Diagnóstico") {
                    NavigationLink("Ver registro") { LogView() }
                }
            }
            .navigationTitle("Ajustes")
        }
    }
}
