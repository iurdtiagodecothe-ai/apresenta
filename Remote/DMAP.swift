import Foundation

// MARK: - DMAP: formato de dados que o iTunes/Música usa nas respostas

struct DMAPNode {
    let tag: String
    let data: Data

    var isContainer: Bool { DMAP.containers.contains(tag) }

    var children: [DMAPNode] {
        isContainer ? DMAP.parse(data) : []
    }

    func child(_ name: String) -> DMAPNode? {
        children.first { $0.tag == name }
    }

    func all(_ name: String) -> [DMAPNode] {
        children.filter { $0.tag == name }
    }

    var string: String {
        String(data: data, encoding: .utf8) ?? ""
    }

    var int: Int {
        var value: UInt64 = 0
        for byte in data.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        return Int(truncatingIfNeeded: value)
    }

    var uint64: UInt64 {
        var value: UInt64 = 0
        for byte in data.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }

    /// Valor de 8 bytes em texto hexadecimal, como o protocolo pede (0x...)
    var hex64: String {
        "0x" + String(format: "%016llX", uint64)
    }
}

enum DMAP {
    static let containers: Set<String> = [
        "mlog", "mlcl", "mlit", "avdb", "aply", "apso", "abro", "agal", "abal", "abar",
        "mccr", "cmst", "casp", "mdcl", "cmpa", "msrv", "mupd", "mbcl", "adbs", "cmgt",
        "ceQR", "ceQA", "ceQS", "mqt1", "agar"
    ]

    static func parse(_ data: Data) -> [DMAPNode] {
        let bytes = [UInt8](data)
        var nodes: [DMAPNode] = []
        var i = 0
        while i + 8 <= bytes.count {
            let tagBytes = Array(bytes[i..<(i + 4)])
            let tag = String(bytes: tagBytes, encoding: .ascii) ?? "????"
            let b0 = Int(bytes[i + 4])
            let b1 = Int(bytes[i + 5])
            let b2 = Int(bytes[i + 6])
            let b3 = Int(bytes[i + 7])
            let length = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
            i += 8
            if length < 0 || i + length > bytes.count { break }
            let payload = Data(bytes[i..<(i + length)])
            nodes.append(DMAPNode(tag: tag, data: payload))
            i += length
        }
        return nodes
    }

    static func root(_ data: Data) -> DMAPNode? {
        parse(data).first
    }

    // MARK: Montar respostas (usado no pareamento)

    static func encode(_ tag: String, payload: Data) -> Data {
        var out = Data(tag.utf8)
        let n = payload.count
        out.append(UInt8((n >> 24) & 0xFF))
        out.append(UInt8((n >> 16) & 0xFF))
        out.append(UInt8((n >> 8) & 0xFF))
        out.append(UInt8(n & 0xFF))
        out.append(payload)
        return out
    }

    static func encode(_ tag: String, string: String) -> Data {
        encode(tag, payload: Data(string.utf8))
    }

    static func encode(_ tag: String, uint64: UInt64) -> Data {
        var payload = Data()
        var shift: UInt64 = 56
        for _ in 0..<8 {
            payload.append(UInt8((uint64 >> shift) & 0xFF))
            if shift >= 8 { shift -= 8 }
        }
        return encode(tag, payload: payload)
    }
}
