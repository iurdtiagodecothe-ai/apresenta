import SwiftUI

// MARK: - Bíblia: buscar, escolher versículos e adicionar como slides

private enum BibleRoute: Hashable {
    case book(Int)
    case chapter(Int, Int)
}

struct BibleView: View {
    let onAdd: ([Slide]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(BibleStore.self) private var bible

    @AppStorage("bibleVersion") private var versionRaw = BibleVersion.pt.rawValue
    @State private var path: [BibleRoute] = []
    @State private var query = ""
    @State private var hits: [BibleHit] = []
    @State private var searching = false
    @State private var selection: Set<BibleVerseKey> = []
    @State private var together = false

    init(onAdd: @escaping ([Slide]) -> Void) {
        self.onAdd = onAdd
    }

    private var version: BibleVersion { BibleVersion(rawValue: versionRaw) ?? .pt }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Versão", selection: $versionRaw) {
                    ForEach(BibleVersion.allCases) { v in
                        Text("\(v.flag) · \(v.shortName)").tag(v.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                Text(version.title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)

                if !bible.isReady(version) {
                    Spacer()
                    if bible.failed {
                        Text("Não foi possível abrir esta versão.").foregroundStyle(.secondary)
                    } else {
                        ProgressView("Abrindo a Bíblia…")
                    }
                    Spacer()
                } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    resultsList
                } else {
                    booksList
                }

                if !selection.isEmpty { addBar }
            }
            .navigationTitle("Bíblia")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Versículo (João 3:16) ou palavras")
            .onSubmit(of: .search) { Task { await runSearch() } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Fechar") { dismiss() }
                }
            }
            .navigationDestination(for: BibleRoute.self) { route in
                switch route {
                case .book(let b): chaptersGrid(book: b)
                case .chapter(let b, let c): versesList(book: b, chapter: c)
                }
            }
            .task(id: versionRaw) { await bible.ensureLoaded(version) }
            .onChange(of: query) { _, new in
                if new.trimmingCharacters(in: .whitespaces).isEmpty { hits = [] }
            }
        }
    }

    // MARK: Lista de livros

    private var booksList: some View {
        List {
            Section("Antigo Testamento") {
                ForEach(0..<39, id: \.self) { i in bookRow(i) }
            }
            Section("Novo Testamento") {
                ForEach(39..<66, id: \.self) { i in bookRow(i) }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func bookRow(_ i: Int) -> some View {
        Button {
            path.append(.book(i))
        } label: {
            HStack {
                Text(version.bookNames[i]).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
    }

    private func chaptersGrid(book: Int) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                ForEach(1...max(1, bible.chapterCount(version, book: book)), id: \.self) { c in
                    Button {
                        path.append(.chapter(book, c))
                    } label: {
                        Text("\(c)")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.primary)
                    }
                }
            }
            .padding()
        }
        .navigationTitle(version.bookNames[book])
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Versículos de um capítulo

    private func versesList(book: Int, chapter: Int) -> some View {
        let verses = bible.verses(version, book: book, chapter: chapter)
        return VStack(spacing: 0) {
            List {
                ForEach(Array(verses.enumerated()), id: \.offset) { i, text in
                    let key = BibleVerseKey(book: book, chapter: chapter, verse: i + 1)
                    let on = selection.contains(key)
                    Button {
                        if on { selection.remove(key) } else { selection.insert(key) }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(i + 1)")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                                .frame(width: 26, alignment: .trailing)
                            Text(text)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? Color.accentColor : Color.secondary.opacity(0.5))
                        }
                    }
                    .listRowBackground(on ? Color.accentColor.opacity(0.15) : nil)
                }
            }
            .listStyle(.plain)
            if !selection.isEmpty { addBar }
        }
        .navigationTitle("\(version.bookNames[book]) \(chapter)")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Resultados da busca

    @ViewBuilder
    private var resultsList: some View {
        if let ref = bible.parseReference(query, version: version) {
            List {
                Section("Ir para") {
                    Button {
                        if let from = ref.verseFrom {
                            let to = max(from, ref.verseTo ?? from)
                            for v in from...to {
                                selection.insert(BibleVerseKey(book: ref.book, chapter: ref.chapter, verse: v))
                            }
                        }
                        path = [.book(ref.book), .chapter(ref.book, ref.chapter)]
                    } label: {
                        Label(refTitle(ref), systemImage: "book")
                    }
                }
                searchRows
            }
        } else {
            List { searchRows }
        }
    }

    @ViewBuilder
    private var searchRows: some View {
        if searching {
            HStack { Spacer(); ProgressView(); Spacer() }
        } else if hits.isEmpty {
            Text("Toque em Buscar no teclado para procurar por palavras.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            Section("Versículos encontrados") {
                ForEach(hits) { hit in
                    let on = selection.contains(hit.key)
                    Button {
                        if on { selection.remove(hit.key) } else { selection.insert(hit.key) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(version.bookNames[hit.key.book]) \(hit.key.chapter):\(hit.key.verse)")
                                .font(.caption.bold())
                                .foregroundStyle(Color.accentColor)
                            Text(hit.text)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .listRowBackground(on ? Color.accentColor.opacity(0.15) : nil)
                }
            }
        }
    }

    private func refTitle(_ r: BibleReference) -> String {
        var s = "\(version.bookNames[r.book]) \(r.chapter)"
        if let f = r.verseFrom {
            s += ":\(f)"
            if let t = r.verseTo, t > f { s += "-\(t)" }
        }
        return s
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        hits = await bible.search(q, version: version)
        searching = false
    }

    // MARK: Barra de adicionar

    private var addBar: some View {
        VStack(spacing: 8) {
            Divider()
            Toggle("Juntar tudo num slide só", isOn: $together)
                .padding(.horizontal)
            HStack(spacing: 12) {
                Button("Limpar", role: .destructive) { selection.removeAll() }
                    .buttonStyle(.bordered)
                Button {
                    let slides = bible.slides(for: selection, version: version, together: together)
                    onAdd(slides)
                    dismiss()
                } label: {
                    Label("Adicionar \(together ? "1 slide" : "\(selection.count) slide(s)")",
                          systemImage: "plus.rectangle.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal)
            .padding(.bottom, 10)
        }
        .background(.bar)
    }
}
