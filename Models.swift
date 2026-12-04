import Foundation
import UIKit
import PDFKit
import AVFoundation

// MARK: - Modelos

struct Slide: Identifiable, Codable, Hashable {
    var id = UUID()
    var imageFile: String?          // nome do arquivo em Documents/Media
    var text: String = ""           // texto grande no slide (avisos, versículo...)
    var notes: String = ""          // notas só para você
    var fillScreen: Bool = false    // true = preencher a tela (corta), false = caber inteira
    var videoFile: String?          // se for vídeo: arquivo em Documents/Media
    var posterFile: String?         // miniatura do vídeo (imagem)
    var videoLoop: Bool?            // repetir
    var videoMuted: Bool?           // sem som
    var videoAutoplay: Bool?        // iniciar sozinho ao entrar no ar

    var isVideo: Bool { videoFile != nil }
}

struct Track: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var file: String                // nome do arquivo em Documents/Media
}

struct Deck: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var slides: [Slide] = []
    var tracks: [Track] = []
    var updated = Date()
}

// MARK: - Arquivos de mídia

enum Media {
    static var dir: URL {
        let url = URL.documentsDirectory.appending(path: "Media")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(_ name: String) -> URL {
        dir.appending(path: name)
    }

    /// Copia qualquer arquivo (ex.: vídeo) para dentro do app e devolve o nome salvo.
    static func copyIn(_ url: URL, defaultExt: String = "mov") -> String? {
        let ext = url.pathExtension.isEmpty ? defaultExt : url.pathExtension
        let name = UUID().uuidString + "." + ext
        do {
            try FileManager.default.copyItem(at: url, to: Media.url(name))
            return name
        } catch {
            print("Erro ao copiar arquivo: \(error)")
            return nil
        }
    }

    /// Copia um arquivo de áudio (MP3, M4A, WAV…) para dentro do app e devolve a faixa.
    static func importAudio(_ url: URL) -> Track? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension
        let fileName = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
        do {
            try FileManager.default.copyItem(at: url, to: Media.url(fileName))
            return Track(name: url.deletingPathExtension().lastPathComponent, file: fileName)
        } catch {
            print("Erro ao importar música: \(error)")
            return nil
        }
    }
}

// MARK: - Imagens (importar, reduzir, cache)

final class ImageStore {
    static let shared = ImageStore()

    private let full = NSCache<NSString, UIImage>()
    private let thumbs = NSCache<NSString, UIImage>()

    private init() {
        full.countLimit = 8
        thumbs.countLimit = 300
    }

    /// Carrega a imagem (com cache). `thumbnail` devolve uma versão pequena para miniaturas.
    func image(_ file: String, thumbnail: Bool) -> UIImage? {
        let key = file as NSString
        if thumbnail {
            if let cached = thumbs.object(forKey: key) { return cached }
            guard let img = UIImage(contentsOfFile: Media.url(file).path) else { return nil }
            let small = img.preparingThumbnail(of: CGSize(width: 640, height: 640)) ?? img
            thumbs.setObject(small, forKey: key)
            return small
        } else {
            if let cached = full.object(forKey: key) { return cached }
            guard let img = UIImage(contentsOfFile: Media.url(file).path) else { return nil }
            let ready = img.preparingForDisplay() ?? img
            full.setObject(ready, forKey: key)
            return ready
        }
    }

    /// Salva uma imagem (reduzida a no máximo 3840 px) e devolve o nome do arquivo.
    static func save(_ data: Data) -> String? {
        guard let img = UIImage(data: data) else { return nil }
        let resized = img.downscaled(maxDimension: 3840)
        guard let jpg = resized.jpegData(compressionQuality: 0.9) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try jpg.write(to: Media.url(name))
            return name
        } catch {
            return nil
        }
    }

    /// Cria uma miniatura (JPEG) a partir de um vídeo já salvo em Media.
    static func poster(forVideo file: String) async -> String? {
        let asset = AVURLAsset(url: Media.url(file))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1080)
        let total = (try? await asset.load(.duration).seconds) ?? 0
        let time = CMTime(seconds: total.isFinite ? min(1, total / 10) : 0, preferredTimescale: 600)
        guard let result = try? await generator.image(at: time),
              let jpg = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.85) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try jpg.write(to: Media.url(name))
            return name
        } catch {
            return nil
        }
    }

    /// Converte cada página de um PDF em imagem e devolve os nomes dos arquivos.
    /// (Exporte seu Keynote / PowerPoint como PDF e importe aqui.)
    static func importPDF(_ url: URL) -> [String] {
        guard let doc = PDFDocument(url: url) else { return [] }
        var files: [String] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            guard box.width > 0, box.height > 0 else { continue }
            let scale = 2560 / max(box.width, box.height)
            let size = CGSize(width: box.width * scale, height: box.height * scale)
            let image = page.thumbnail(of: size, for: .mediaBox)
            guard let jpg = image.jpegData(compressionQuality: 0.9) else { continue }
            let name = UUID().uuidString + ".jpg"
            if (try? jpg.write(to: Media.url(name))) != nil {
                files.append(name)
            }
        }
        return files
    }
}

extension UIImage {
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let factor = min(1, maxDimension / max(longest, 1))
        let target = CGSize(
            width: (size.width * factor).rounded(),
            height: (size.height * factor).rounded()
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            self.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
