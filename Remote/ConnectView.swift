import SwiftUI

struct ConnectView: View {
    @Environment(RemoteModel.self) private var model
    @State private var showLog = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                        .padding(.top, 20)
                    Text("Remote Culto")
                        .font(.largeTitle.bold())
                    content
                    Button("Ver diagnóstico") { showLog = true }
                        .font(.footnote)
                        .padding(.top, 10)
                }
                .padding(24)
            }
            .sheet(isPresented: $showLog) { NavigationStack { LogView() } }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .pairing:
            pairingContent
        case .connecting(let what):
            VStack(spacing: 12) {
                ProgressView()
                Text("Conectando: \(what)")
                    .foregroundStyle(.secondary)
            }
        case .reconnecting:
            VStack(spacing: 12) {
                ProgressView()
                Text("Reconectando ao computador…")
                    .foregroundStyle(.secondary)
            }
        default:
            VStack(spacing: 12) {
                ProgressView()
                Text("Procurando o computador…")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var pairingContent: some View {
        VStack(spacing: 20) {
            Text(model.code.map { String($0) }.joined(separator: "  "))
                .font(.system(size: 56, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text("No iTunes do Windows, clique no botão Remote (no alto, à esquerda) e digite este código. No Música do Mac, escolha este aparelho na lista que aparece junto com a biblioteca.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            if !model.hosts.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Computadores encontrados")
                        .font(.headline)
                    ForEach(model.hosts) { host in
                        Button {
                            model.connectManual(host)
                        } label: {
                            HStack {
                                Image(systemName: "desktopcomputer")
                                VStack(alignment: .leading) {
                                    Text(host.library)
                                    Text(host.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Se o computador já foi pareado com este app, toque nele para conectar.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct LogView: View {
    @Environment(RemoteModel.self) private var model

    var body: some View {
        ScrollView {
            Text(model.log.isEmpty ? "Sem registros ainda." : model.log.joined(separator: "\n"))
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Diagnóstico")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Copiar") { UIPasteboard.general.string = model.log.joined(separator: "\n") }
            }
        }
    }
}
