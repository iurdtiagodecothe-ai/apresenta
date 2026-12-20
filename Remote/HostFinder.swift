import Foundation

/// Procura computadores com iTunes/Música na rede (serviço Bonjour _touch-able._tcp).
final class HostFinder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var hosts: [String: FoundHost] = [:]

    var onUpdate: (([FoundHost]) -> Void)?

    func start() {
        stop()
        services = []
        hosts = [:]
        browser.delegate = self
        browser.searchForServices(ofType: "_touch-able._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        for s in services { s.stop() }
    }

    private func publish() {
        onUpdate?(hosts.values.sorted { $0.library < $1.library })
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 8)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        hosts[service.name] = nil
        services.removeAll { $0 == service }
        publish()
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let ip = Self.ipv4(from: sender.addresses ?? []) else { return }
        var library = sender.name
        if let txt = sender.txtRecordData() {
            let dict = NetService.dictionary(fromTXTRecord: txt)
            if let raw = dict["CtlN"], let text = String(data: raw, encoding: .utf8), !text.isEmpty {
                library = text
            }
        }
        hosts[sender.name] = FoundHost(id: sender.name, library: library, address: ip, port: sender.port)
        publish()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {}

    private static func ipv4(from addresses: [Data]) -> String? {
        for data in addresses {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let ok: Bool = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
                guard let base = raw.baseAddress else { return false }
                let sa = base.assumingMemoryBound(to: sockaddr.self)
                guard sa.pointee.sa_family == sa_family_t(AF_INET) else { return false }
                return getnameinfo(sa, socklen_t(data.count), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            }
            if ok { return String(cString: host) }
        }
        return nil
    }
}
