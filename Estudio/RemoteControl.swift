import Foundation
import Network
import Observation
import SwiftUI

/// Controle remoto pela rede Wi-Fi: um Stream Deck (no PC ou Mac) abre links como
/// http://IP-DO-IPAD:8080/gravar e o app executa a ação.
@MainActor @Observable
final class RemoteControl {
    static let port: UInt16 = 8080
    static let commands: [(path: String, title: String)] = [
        ("gravar", "Gravar / parar"),
        ("aovivo", "Iniciar / encerrar transmissão"),
        ("mudo", "Ligar / desligar mudo"),
        ("virar", "Virar câmera"),
        ("modo/gravar", "Ir para Gravar"),
        ("modo/aovivo", "Ir para Ao vivo"),
        ("cena/unica", "Cena: câmera única"),
        ("cena/canto", "Cena: você no canto"),
        ("cena/lado", "Cena: lado a lado"),
        ("status", "Ver o estado atual")
    ]

    var running = false
    var address = "—"
    var lastCommand = ""

    /// Recebe (comando, argumento) e devolve o texto da resposta.
    @ObservationIgnored var handler: ((String, String?) -> String)?
    @ObservationIgnored private var listener: NWListener?

    func start() {
        guard listener == nil else { return }
        address = Self.wifiAddress() ?? "sem Wi-Fi"
        do {
            let l = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: Self.port)!)
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .global())
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                    let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    Task { @MainActor in
                        let body = self?.process(text) ?? "erro"
                        let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n"
                        conn.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in conn.cancel() })
                    }
                }
            }
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    if case .ready = state { self?.running = true }
                    if case .failed = state { self?.running = false; self?.listener = nil }
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            running = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        running = false
    }

    private func process(_ request: String) -> String {
        guard let line = request.components(separatedBy: "\r\n").first else { return "pedido inválido" }
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return "pedido inválido" }
        var path = String(parts[1]).removingPercentEncoding ?? String(parts[1])
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        let segs = path.split(separator: "/").map(String.init)
        guard let cmd = segs.first else { return "Apresenta Estúdio — controle remoto ativo" }
        lastCommand = path
        return handler?(cmd, segs.count > 1 ? segs[1] : nil) ?? "app não está pronto"
    }

    static func wifiAddress() -> String? {
        var result: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let i = p.pointee
            if i.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: i.ifa_name) == "en0" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(i.ifa_addr, socklen_t(i.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                result = String(cString: host)
            }
            ptr = i.ifa_next
        }
        return result
    }
}

struct RemoteHelpView: View {
    let remote: RemoteControl
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Como usar no Stream Deck") {
                    Text("1. Deixe o iPad e o PC/Mac na mesma rede Wi-Fi.\n2. No Stream Deck, arraste a ação “Abrir site” (Website) para um botão.\n3. Cole um dos links abaixo e, se houver a opção, marque para abrir em segundo plano.\n4. A primeira vez, o iPad pede permissão de rede local: toque em Permitir.")
                        .font(.callout)
                }
                Section(remote.running ? "Ativo em \(remote.address)" : "Desativado") {
                    ForEach(RemoteControl.commands, id: \.path) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.title).font(.subheadline.bold())
                            Text("http://\(remote.address):\(RemoteControl.port)/\(c.path)")
                                .font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }
                Section("Teclado (teclado externo ou pad de macros no iPad)") {
                    Text("⌘R gravar · ⌘L ao vivo · ⌘M mudo · ⌘F virar câmera · ⌘1/⌘2/⌘3 cenas")
                        .font(.callout)
                }
            }
            .navigationTitle("Controle remoto")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
