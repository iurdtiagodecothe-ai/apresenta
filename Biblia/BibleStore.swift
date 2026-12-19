import Foundation
import Observation

// MARK: - Versões da Bíblia (todas em domínio público)

enum BibleVersion: String, CaseIterable, Identifiable {
    case pt, en, es
    var id: String { rawValue }

    var flag: String {
        switch self {
        case .pt: return "PT"
        case .en: return "EN"
        case .es: return "ES"
        }
    }

    var title: String {
        switch self {
        case .pt: return "Tradução Brasileira (1917)"
        case .en: return "King James Version"
        case .es: return "Reina-Valera (1909)"
        }
    }

    var shortName: String {
        switch self {
        case .pt: return "TB"
        case .en: return "KJV"
        case .es: return "RV1909"
        }
    }

    var resource: String { "bible_\(rawValue)" }

    var bookNames: [String] {
        switch self {
        case .pt: return BibleNames.pt
        case .en: return BibleNames.en
        case .es: return BibleNames.es
        }
    }
}

enum BibleNames {
    static let pt = [
        "Gênesis", "Êxodo", "Levítico", "Números", "Deuteronômio", "Josué", "Juízes", "Rute",
        "1 Samuel", "2 Samuel", "1 Reis", "2 Reis", "1 Crônicas", "2 Crônicas", "Esdras", "Neemias",
        "Ester", "Jó", "Salmos", "Provérbios", "Eclesiastes", "Cantares", "Isaías", "Jeremias",
        "Lamentações", "Ezequiel", "Daniel", "Oseias", "Joel", "Amós", "Obadias", "Jonas",
        "Miqueias", "Naum", "Habacuque", "Sofonias", "Ageu", "Zacarias", "Malaquias",
        "Mateus", "Marcos", "Lucas", "João", "Atos", "Romanos", "1 Coríntios", "2 Coríntios",
        "Gálatas", "Efésios", "Filipenses", "Colossenses", "1 Tessalonicenses", "2 Tessalonicenses",
        "1 Timóteo", "2 Timóteo", "Tito", "Filemom", "Hebreus", "Tiago", "1 Pedro", "2 Pedro",
        "1 João", "2 João", "3 João", "Judas", "Apocalipse"
    ]
    static let en = [
        "Genesis", "Exodus", "Leviticus", "Numbers", "Deuteronomy", "Joshua", "Judges", "Ruth",
        "1 Samuel", "2 Samuel", "1 Kings", "2 Kings", "1 Chronicles", "2 Chronicles", "Ezra", "Nehemiah",
        "Esther", "Job", "Psalms", "Proverbs", "Ecclesiastes", "Song of Solomon", "Isaiah", "Jeremiah",
        "Lamentations", "Ezekiel", "Daniel", "Hosea", "Joel", "Amos", "Obadiah", "Jonah",
        "Micah", "Nahum", "Habakkuk", "Zephaniah", "Haggai", "Zechariah", "Malachi",
        "Matthew", "Mark", "Luke", "John", "Acts", "Romans", "1 Corinthians", "2 Corinthians",
        "Galatians", "Ephesians", "Philippians", "Colossians", "1 Thessalonians", "2 Thessalonians",
        "1 Timothy", "2 Timothy", "Titus", "Philemon", "Hebrews", "James", "1 Peter", "2 Peter",
        "1 John", "2 John", "3 John", "Jude", "Revelation"
    ]
    static let es = [
        "Génesis", "Éxodo", "Levítico", "Números", "Deuteronomio", "Josué", "Jueces", "Rut",
        "1 Samuel", "2 Samuel", "1 Reyes", "2 Reyes", "1 Crónicas", "2 Crónicas", "Esdras", "Nehemías",
        "Ester", "Job", "Salmos", "Proverbios", "Eclesiastés", "Cantares", "Isaías", "Jeremías",
        "Lamentaciones", "Ezequiel", "Daniel", "Oseas", "Joel", "Amós", "Abdías", "Jonás",
        "Miqueas", "Nahúm", "Habacuc", "Sofonías", "Hageo", "Zacarías", "Malaquías",
        "Mateo", "Marcos", "Lucas", "Juan", "Hechos", "Romanos", "1 Corintios", "2 Corintios",
        "Gálatas", "Efesios", "Filipenses", "Colosenses", "1 Tesalonicenses", "2 Tesalonicenses",
        "1 Timoteo", "2 Timoteo", "Tito", "Filemón", "Hebreos", "Santiago", "1 Pedro", "2 Pedro",
        "1 Juan", "2 Juan", "3 Juan", "Judas", "Apocalipsis"
    ]
}

struct BibleVerseKey: Hashable, Comparable {
    var book: Int
    var chapter: Int   // começa em 1
    var verse: Int     // começa em 1

    static func < (a: BibleVerseKey, b: BibleVerseKey) -> Bool {
        if a.book != b.book { return a.book < b.book }
        if a.chapter != b.chapter { return a.chapter < b.chapter }
        return a.verse < b.verse
    }
}

struct BibleHit: Identifiable {
    var key: BibleVerseKey
    var text: String
    var id: BibleVerseKey { key }
}

struct BibleReference {
    var book: Int
    var chapter: Int
    var verseFrom: Int?
    var verseTo: Int?
}

// MARK: - Leitura e busca

@MainActor @Observable
final class BibleStore {
    static let shared = BibleStore()

    private(set) var loaded: [BibleVersion: [[[String]]]] = [:]
    var failed = false

    func ensureLoaded(_ version: BibleVersion) async {
        if loaded[version] != nil { return }
        let name = version.resource
        let data: [[[String]]] = await Task.detached(priority: .userInitiated) { () -> [[[String]]] in
            guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
                  let raw = try? Data(contentsOf: url),
                  let books = try? JSONDecoder().decode([[[String]]].self, from: raw) else { return [] }
            return books
        }.value
        if data.isEmpty { failed = true }
        loaded[version] = data
    }

    func isReady(_ version: BibleVersion) -> Bool {
        if let d = loaded[version] { return !d.isEmpty }
        return false
    }

    func chapterCount(_ version: BibleVersion, book: Int) -> Int {
        guard let b = loaded[version], book < b.count else { return 0 }
        return b[book].count
    }

    func verses(_ version: BibleVersion, book: Int, chapter: Int) -> [String] {
        guard let b = loaded[version], book < b.count,
              chapter >= 1, chapter <= b[book].count else { return [] }
        return b[book][chapter - 1]
    }

    func text(_ version: BibleVersion, _ key: BibleVerseKey) -> String? {
        let v = verses(version, book: key.book, chapter: key.chapter)
        guard key.verse >= 1, key.verse <= v.count else { return nil }
        return v[key.verse - 1]
    }

    /// "João 3:16", "jo 3 16-18", "salmos 23"
    func parseReference(_ input: String, version: BibleVersion) -> BibleReference? {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let regex = try? NSRegularExpression(
                pattern: #"^(.+?)\s+(\d+)(?:\s*[:\.,\s]\s*(\d+)(?:\s*[-–]\s*(\d+))?)?$"#
              ) else { return nil }
        let range = NSRange(query.startIndex..., in: query)
        guard let m = regex.firstMatch(in: query, range: range) else { return nil }

        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: query) else { return nil }
            return String(query[rr])
        }
        guard let bookText = group(1), let chapterText = group(2), let chapter = Int(chapterText) else { return nil }

        func fold(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .replacingOccurrences(of: ".", with: "")
                .replacingOccurrences(of: " ", with: "")
        }
        let wanted = fold(bookText)
        guard !wanted.isEmpty else { return nil }
        let names = version.bookNames.map(fold)
        let index = names.firstIndex { $0.hasPrefix(wanted) } ?? names.firstIndex { $0.contains(wanted) }
        guard let book = index else { return nil }
        return BibleReference(
            book: book,
            chapter: chapter,
            verseFrom: group(3).flatMap { Int($0) },
            verseTo: group(4).flatMap { Int($0) }
        )
    }

    /// Busca por palavras (todas precisam aparecer no versículo).
    func search(_ text: String, version: BibleVersion, limit: Int = 100) async -> [BibleHit] {
        guard let books = loaded[version] else { return [] }
        let words = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(whereSeparator: { $0 == " " })
            .map(String.init)
            .filter { $0.count >= 2 }
        guard !words.isEmpty else { return [] }

        return await Task.detached(priority: .userInitiated) { () -> [BibleHit] in
            var hits: [BibleHit] = []
            for (b, chapters) in books.enumerated() {
                for (c, verses) in chapters.enumerated() {
                    for (v, verse) in verses.enumerated() {
                        let folded = verse.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                        if words.allSatisfy({ folded.contains($0) }) {
                            hits.append(BibleHit(key: BibleVerseKey(book: b, chapter: c + 1, verse: v + 1), text: verse))
                            if hits.count >= limit { return hits }
                        }
                    }
                }
            }
            return hits
        }.value
    }

    // MARK: Montar slides

    func reference(_ version: BibleVersion, _ keys: [BibleVerseKey]) -> String {
        guard let first = keys.first, let last = keys.last else { return "" }
        let name = version.bookNames[first.book]
        if keys.count == 1 { return "\(name) \(first.chapter):\(first.verse)" }
        if first.book == last.book && first.chapter == last.chapter {
            return "\(name) \(first.chapter):\(first.verse)-\(last.verse)"
        }
        return "\(name) \(first.chapter):\(first.verse) – \(version.bookNames[last.book]) \(last.chapter):\(last.verse)"
    }

    /// Um slide por versículo, ou todos juntos num slide só.
    func slides(for selection: Set<BibleVerseKey>, version: BibleVersion, together: Bool) -> [Slide] {
        let keys = selection.sorted()
        guard !keys.isEmpty else { return [] }

        func slide(_ group: [BibleVerseKey]) -> Slide {
            let body = group.compactMap { text(version, $0) }
                .joined(separator: group.count > 1 ? " " : "")
            let ref = reference(version, group) + " (" + version.shortName + ")"
            return Slide(text: "\(body)\n\n— \(ref)")
        }
        if together { return [slide(keys)] }
        return keys.map { slide([$0]) }
    }
}
