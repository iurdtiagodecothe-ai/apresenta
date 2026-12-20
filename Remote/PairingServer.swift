import Foundation
import Network
import CryptoKit

/// Faz o app aparecer como "Remote" para o iTunes/Música e aceita o código de 4 dígitos.
final class PairingServer {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "remoteculto.pairing")
    private let guid: String
    private let deviceName: String
    private var code = "0000"

    var onLog: ((String) -> Void)?
    var onPaired: ((String) -> Void)?

    init(guid: String, deviceName: String) {
        self.guid = guid
        self.deviceName = deviceName
    }

    func start(code: String) throws {
        stop()
        self.code = code
        let l = try NWListener(using: .tcp)
        let txt: [String: Data] = [
            "txtvers": Data("1".utf8),
            "DvNm": Data(deviceName.utf8),
            "RemV": Data("10000".utf8),
            "DvTy": Data("iPod".utf8),
            "RemN": Data("Remote".utf8),
            "Pair": Data(guid.utf8)
        ]
        let txtData = NetService.data(fromTXTRecord: txt)
        let serviceName = String((guid + guid + guid).prefix(40))
        l.service = NWListener.Service(name: serviceName, type: "_touch-remote._tcp", txtRecord: txtData)
        l.stateUpdateHandler = { [weak self] state in
            self?.onLog?("Pareamento: \(state)")
        }
        l.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self = self else { conn.cancel(); return }
            var buf = buffer
            if let data = data { buf.append(data) }
            if let text = String(data: buf, encoding: .utf8), text.contains("\r\n\r\n") {
                self.respond(conn, request: text)
            } else if isComplete || error != nil {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    private func expectedHash(for code: String) -> String {
        var data = Data(guid.utf8)
        for byte in code.utf8 {
            data.append(byte)
            data.append(0)
        }
        let digest = Insecure.MD5.hash(data: data)
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    private func respond(_ conn: NWConnection, request: String) {
        let firstLine = request.components(separatedBy: "\r\n").first ?? ""
        onLog?("Pedido recebido: \(firstLine.prefix(160))")
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2,
              let comps = URLComponents(string: "http://x" + String(parts[1])) else {
            send(conn, status: "400 Bad Request", body: Data())
            return
        }
        if comps.path == "/pair" {
            let items = comps.queryItems ?? []
            let given = (items.first { $0.name == "pairingcode" }?.value ?? "").uppercased()
            let serviceName = items.first { $0.name == "servicename" }?.value ?? ""
            if given == expectedHash(for: code) {
                var payload = Data()
                payload.append(DMAP.encode("cmpg", uint64: UInt64(guid, radix: 16) ?? 0))
                payload.append(DMAP.encode("cmnm", string: deviceName))
                payload.append(DMAP.encode("cmty", string: "iPhone"))
                let body = DMAP.encode("cmpa", payload: payload)
                send(conn, status: "200 OK", body: body)
                onLog?("Código aceito. Serviço: \(serviceName)")
                onPaired?(serviceName)
            } else {
                onLog?("Código errado recebido do computador")
                send(conn, status: "500 Internal Server Error", body: Data())
            }
        } else {
            send(conn, status: "404 Not Found", body: Data())
        }
    }

    private func send(_ conn: NWConnection, status: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/x-dmap-tagged\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }
}
