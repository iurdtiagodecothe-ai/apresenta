import Foundation
import SwiftUI
import UIKit

// MARK: - Backup: exportar e importar apresentações (arquivo .apresenta)
// O arquivo é um ZIP sem compressão com: manifest.json (as apresentações, mais as letras
// quando for o backup completo) e a pasta media/ (imagens, vídeos e músicas).

enum BackupError: LocalizedError {
    case invalidFile
    case tooLarge
    case nothingFound

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "O arquivo não é um backup válido do Apresenta."
        case .tooLarge: return "Os arquivos são grandes demais para um único backup (mais de 4 GB). Exporte uma apresentação por vez."
        case .nothingFound: return "Nenhuma apresentação foi encontrada neste arquivo."
        }
    }
}

struct BackupManifest: Codable {
    var version = 1
    var decks: [Deck]
    var songs: [Song] = []
}

struct ImportResult {
    var decks: [Deck]
    var songs: [Song]
}

enum Backup {
    // MARK: Exportar

    /// Cria o arquivo de backup numa pasta temporária e devolve o endereço.
    /// Pode demorar com vídeos grandes: chame fora da thread principal.
    static func export(decks: [Deck], songs: [Song], fileName: String) throws -> URL {
        let safe = fileName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let out = FileManager.default.temporaryDirectory
            .appending(path: (safe.isEmpty ? "Apresenta" : safe) + ".apresenta")
        try? FileManager.default.removeItem(at: out)

        let zip = try ZipWriter(url: out)
        let manifest = BackupManifest(decks: decks, songs: songs)
        let enc = JSONEncoder()
        try zip.add(name: "manifest.json", data: try enc.encode(manifest))

        var files = Set<String>()
        for deck in decks {
            for s in deck.slides {
                for f in [s.imageFile, s.videoFile, s.posterFile].compactMap({ $0 }) { files.insert(f) }
            }
            for t in deck.tracks { files.insert(t.file) }
        }
        for name in files.sorted() {
            let url = Media.url(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            try zip.add(name: "media/" + name, fileURL: url)
        }
        try zip.finish()
        return out
    }

    // MARK: Importar

    /// Lê um backup, copia as mídias para o app (com nomes novos) e devolve as apresentações.
    static func importFile(_ url: URL) throws -> ImportResult {
        let reader = try ZipReader(url: url)
        guard let manifestData = try reader.data(named: "manifest.json"),
              let manifest = try? JSONDecoder().decode(BackupManifest.self, from: manifestData) else {
            throw BackupError.invalidFile
        }
        guard !manifest.decks.isEmpty || !manifest.songs.isEmpty else { throw BackupError.nothingFound }

        var renamed: [String: String] = [:]
        func newName(_ old: String?) -> String? {
            guard let old else { return nil }
            if let done = renamed[old] { return done }
            let ext = (old as NSString).pathExtension
            let name = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
            let ok = (try? reader.extract(named: "media/" + old, to: Media.url(name))) ?? false
            guard ok else { return nil }
            renamed[old] = name
            return name
        }

        var decks: [Deck] = []
        for original in manifest.decks {
            var deck = original
            deck.id = UUID()
            deck.slides = original.slides.map { slide in
                var s = slide
                s.id = UUID()
                s.imageFile = newName(slide.imageFile)
                s.videoFile = newName(slide.videoFile)
                s.posterFile = newName(slide.posterFile)
                return s
            }
            deck.tracks = original.tracks.compactMap { track in
                guard let f = newName(track.file) else { return nil }
                var t = track
                t.id = UUID()
                t.file = f
                return t
            }
            decks.append(deck)
        }
        return ImportResult(decks: decks, songs: manifest.songs)
    }
}

// MARK: - ZIP (sem compressão)

private enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    static func update(_ crc: UInt32, _ data: Data) -> UInt32 {
        var c = crc
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for b in raw { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c
    }
}

private extension Data {
    mutating func appendLE16(_ v: UInt16) {
        append(UInt8(v & 0xFF)); append(UInt8(v >> 8))
    }
    mutating func appendLE32(_ v: UInt32) {
        append(UInt8(v & 0xFF)); append(UInt8((v >> 8) & 0xFF))
        append(UInt8((v >> 16) & 0xFF)); append(UInt8((v >> 24) & 0xFF))
    }
}

final class ZipWriter {
    private struct Entry {
        var name: String
        var crc: UInt32
        var size: UInt32
        var offset: UInt32
    }

    private let handle: FileHandle
    private var entries: [Entry] = []
    private var position: UInt64 = 0
    private let chunk = 1_048_576

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
    }

    private func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        position += UInt64(data.count)
    }

    private func header(name: String, crc: UInt32, size: UInt32) -> Data {
        let nameBytes = Data(name.utf8)
        var h = Data()
        h.appendLE32(0x04034b50)
        h.appendLE16(20)          // versão
        h.appendLE16(0x0800)      // nomes em UTF-8
        h.appendLE16(0)           // sem compressão
        h.appendLE16(0)           // hora
        h.appendLE16(33)          // data (1980-01-01)
        h.appendLE32(crc)
        h.appendLE32(size)
        h.appendLE32(size)
        h.appendLE16(UInt16(nameBytes.count))
        h.appendLE16(0)
        h.append(nameBytes)
        return h
    }

    func add(name: String, data: Data) throws {
        guard position < 0xFFFF_0000, data.count < 0xFFFF_0000 else { throw BackupError.tooLarge }
        let crc = ~CRC32.update(0xFFFFFFFF, data)
        let offset = UInt32(position)
        try write(header(name: name, crc: crc, size: UInt32(data.count)))
        try write(data)
        entries.append(Entry(name: name, crc: crc, size: UInt32(data.count), offset: offset))
    }

    func add(name: String, fileURL: URL) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let total = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        guard total < 0xFFFF_0000, position + total < 0xFFFF_0000 else { throw BackupError.tooLarge }

        // 1ª passada: CRC
        var crc: UInt32 = 0xFFFFFFFF
        let reader = try FileHandle(forReadingFrom: fileURL)
        defer { try? reader.close() }
        while let part = try reader.read(upToCount: chunk), !part.isEmpty {
            crc = CRC32.update(crc, part)
        }
        crc = ~crc

        // 2ª passada: copiar
        try reader.seek(toOffset: 0)
        let offset = UInt32(position)
        try write(header(name: name, crc: crc, size: UInt32(total)))
        var copied: UInt64 = 0
        while let part = try reader.read(upToCount: chunk), !part.isEmpty {
            try write(part)
            copied += UInt64(part.count)
        }
        guard copied == total else { throw BackupError.invalidFile }
        entries.append(Entry(name: name, crc: crc, size: UInt32(total), offset: offset))
    }

    func finish() throws {
        let start = position
        var central = Data()
        for e in entries {
            let nameBytes = Data(e.name.utf8)
            central.appendLE32(0x02014b50)
            central.appendLE16(20)
            central.appendLE16(20)
            central.appendLE16(0x0800)
            central.appendLE16(0)
            central.appendLE16(0)
            central.appendLE16(33)
            central.appendLE32(e.crc)
            central.appendLE32(e.size)
            central.appendLE32(e.size)
            central.appendLE16(UInt16(nameBytes.count))
            central.appendLE16(0)
            central.appendLE16(0)
            central.appendLE16(0)
            central.appendLE16(0)
            central.appendLE32(0)
            central.appendLE32(e.offset)
            central.append(nameBytes)
        }
        var end = Data()
        end.appendLE32(0x06054b50)
        end.appendLE16(0)
        end.appendLE16(0)
        end.appendLE16(UInt16(entries.count))
        end.appendLE16(UInt16(entries.count))
        end.appendLE32(UInt32(central.count))
        end.appendLE32(UInt32(start))
        end.appendLE16(0)
        try write(central)
        try write(end)
        try handle.close()
    }
}

final class ZipReader {
    private struct Entry {
        var method: UInt16
        var size: UInt32
        var offset: UInt32
    }

    private let url: URL
    private var entries: [String: Entry] = [:]
    private let chunk = 1_048_576

    init(url: URL) throws {
        self.url = url
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }

        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let fileSize = try h.seekToEnd()
        guard fileSize >= 22 else { throw BackupError.invalidFile }

        // Procura o fim do diretório central nos últimos 64 KB
        let tailSize = min(fileSize, 70_000)
        try h.seek(toOffset: fileSize - tailSize)
        let tail = Data(try h.read(upToCount: Int(tailSize)) ?? Data())
        var eocd = -1
        var i = tail.count - 22
        while i >= 0 {
            if tail[i] == 0x50, tail[i + 1] == 0x4b, tail[i + 2] == 0x05, tail[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw BackupError.invalidFile }

        func u16(_ d: Data, _ p: Int) -> Int { Int(d[p]) | (Int(d[p + 1]) << 8) }
        func u32(_ d: Data, _ p: Int) -> Int {
            Int(d[p]) | (Int(d[p + 1]) << 8) | (Int(d[p + 2]) << 16) | (Int(d[p + 3]) << 24)
        }
        let count = u16(tail, eocd + 10)
        let cdSize = u32(tail, eocd + 12)
        let cdOffset = u32(tail, eocd + 16)
        guard UInt64(cdOffset + cdSize) <= fileSize else { throw BackupError.invalidFile }

        try h.seek(toOffset: UInt64(cdOffset))
        let cd = Data(try h.read(upToCount: cdSize) ?? Data())
        var p = 0
        for _ in 0..<count {
            guard p + 46 <= cd.count, u32(cd, p) == 0x02014b50 else { throw BackupError.invalidFile }
            let method = UInt16(u16(cd, p + 10))
            let size = UInt32(u32(cd, p + 24))
            let nameLen = u16(cd, p + 28)
            let extraLen = u16(cd, p + 30)
            let commentLen = u16(cd, p + 32)
            let offset = UInt32(u32(cd, p + 42))
            guard p + 46 + nameLen <= cd.count else { throw BackupError.invalidFile }
            let name = String(decoding: cd[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            entries[name] = Entry(method: method, size: size, offset: offset)
            p += 46 + nameLen + extraLen + commentLen
        }
    }

    func data(named name: String) throws -> Data? {
        guard let e = entries[name] else { return nil }
        guard e.method == 0 else { throw BackupError.invalidFile }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let start = try dataStart(e, h)
        try h.seek(toOffset: start)
        return Data(try h.read(upToCount: Int(e.size)) ?? Data())
    }

    /// Copia um arquivo do backup para o destino, em partes (sem carregar tudo na memória).
    @discardableResult
    func extract(named name: String, to dest: URL) throws -> Bool {
        guard let e = entries[name], e.method == 0 else { return false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        try h.seek(toOffset: try dataStart(e, h))

        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let out = try FileHandle(forWritingTo: dest)
        defer { try? out.close() }
        var remaining = Int(e.size)
        while remaining > 0 {
            guard let part = try h.read(upToCount: min(chunk, remaining)), !part.isEmpty else { break }
            try out.write(contentsOf: part)
            remaining -= part.count
        }
        return remaining == 0
    }

    private func dataStart(_ e: Entry, _ h: FileHandle) throws -> UInt64 {
        try h.seek(toOffset: UInt64(e.offset))
        let head = Data(try h.read(upToCount: 30) ?? Data())
        guard head.count == 30 else { throw BackupError.invalidFile }
        let nameLen = Int(head[26]) | (Int(head[27]) << 8)
        let extraLen = Int(head[28]) | (Int(head[29]) << 8)
        return UInt64(e.offset) + 30 + UInt64(nameLen) + UInt64(extraLen)
    }
}

// MARK: - Compartilhar o arquivo exportado

struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
