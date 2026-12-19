import SwiftUI
import UniformTypeIdentifiers

// MARK: - Letras: buscar, escrever e adicionar como slides

struct LyricsView: View {
    let onAdd: ([Slide]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(LyricsStore.self) private var lyrics

    @State private var query = ""
    @State private var editing: Song?
    @State private var choosing: Song?
    @State private var importing = false

    init(onAdd: @escaping ([Slide]) -> Void) {
        self.onAdd = onAdd
    }

    private var shown: [Song] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = q.isEmpty
            ? lyrics.songs
            : lyrics.songs.filter {
                $0.title.localizedCaseInsensitiveContains(q) || $0.text.localizedCaseInsensitiveContains(q)
            }
        return list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            Group {
                if lyrics.songs.isEmpty {
                    ContentUnavailableView {
                        Label("Nenhuma letra ainda", systemImage: "music.quarternote.3")
                    } description: {
                        Text("Escreva ou cole uma letra, ou importe um arquivo de texto (.txt). Separe as estrofes com uma linha em branco.")
                    } actions: {
                        Button("Nova letra") { editing = Song(title: "", text: "") }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(shown) { song in
                            Button {
                                choosing = song
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title.isEmpty ? "Sem título" : song.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(song.text.replacingOccurrences(of: "\n", with: " "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .swipeActions {
                                Button("Excluir", role: .destructive) { lyrics.delete(song.id) }
                                Button("Editar") { editing = song }.tint(.blue)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Letras")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Buscar por título ou trecho")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { importing = true } label: { Image(systemName: "square.and.arrow.down") }
                        .accessibilityLabel("Importar arquivo de texto")
                    Button { editing = Song(title: "", text: "") } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Nova letra")
                }
            }
            .sheet(item: $editing) { song in
                SongEditor(song: song) { saved in lyrics.save(saved) }
            }
            .sheet(item: $choosing) { song in
                SongAddSheet(song: song) { slides in
                    onAdd(slides)
                    choosing = nil
                    dismiss()
                } onEdit: {
                    choosing = nil
                    editing = song
                }
                .presentationDetents([.medium, .large])
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    lyrics.save(Song(title: url.deletingPathExtension().lastPathComponent, text: text))
                }
            }
        }
    }
}

// MARK: - Escrever / editar

private struct SongEditor: View {
    @State var song: Song
    let onSave: (Song) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Título") {
                    TextField("Nome da música", text: $song.title)
                }
                Section {
                    TextEditor(text: $song.text)
                        .frame(minHeight: 320)
                } header: {
                    Text("Letra")
                } footer: {
                    Text("Deixe uma linha em branco entre as estrofes.")
                }
            }
            .navigationTitle(song.title.isEmpty ? "Nova letra" : song.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        var s = song
                        s.title = s.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(s)
                        dismiss()
                    }
                    .disabled(song.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Escolher como entra na apresentação

private struct SongAddSheet: View {
    let song: Song
    let onAdd: ([Slide]) -> Void
    let onEdit: () -> Void

    @State private var linesPerSlide = 4
    @State private var withTitle = true

    private var preview: [Slide] {
        LyricsStore.slides(for: song, linesPerSlide: linesPerSlide, withTitle: withTitle)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Como dividir") {
                    Stepper("Linhas por slide: \(linesPerSlide)", value: $linesPerSlide, in: 1...8)
                    Toggle("Começar com um slide do título", isOn: $withTitle)
                }
                Section("Prévia: \(preview.count) slide(s)") {
                    ForEach(Array(preview.prefix(4).enumerated()), id: \.offset) { i, s in
                        Text(s.text)
                            .font(.callout)
                            .lineLimit(5)
                    }
                    if preview.count > 4 {
                        Text("… e mais \(preview.count - 4)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(song.title.isEmpty ? "Letra" : song.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Editar", action: onEdit)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Adicionar") { onAdd(preview) }
                        .disabled(preview.isEmpty)
                }
            }
        }
    }
}
