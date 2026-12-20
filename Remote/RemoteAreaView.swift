import SwiftUI

// MARK: - Remote Culto como área do Apresenta
// Mostra a tela de conexão e, depois de conectado, as seções (Culto, Biblioteca,
// Buscar, Tocando, Ajustes) com um seletor no topo.

private enum RemoteSection: Int, CaseIterable, Identifiable {
    case culto, biblioteca, buscar, tocando, ajustes
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .culto: return "Culto"
        case .biblioteca: return "Biblioteca"
        case .buscar: return "Buscar"
        case .tocando: return "Tocando"
        case .ajustes: return "Ajustes"
        }
    }

    var icon: String {
        switch self {
        case .culto: return "play.circle.fill"
        case .biblioteca: return "books.vertical.fill"
        case .buscar: return "magnifyingglass"
        case .tocando: return "waveform"
        case .ajustes: return "gearshape.fill"
        }
    }
}

struct RemoteAreaView: View {
    @Environment(RemoteModel.self) private var model
    @State private var section: RemoteSection = .culto

    var body: some View {
        Group {
            if model.phase == .connected || model.phase == .reconnecting {
                connected
            } else {
                ConnectView()
            }
        }
        .task { model.start() }
    }

    private var connected: some View {
        VStack(spacing: 0) {
            sectionBar
            Divider()
            Group {
                switch section {
                case .culto: CultoView()
                case .biblioteca: LibraryView()
                case .buscar: SearchView()
                case .tocando: NowPlayingView()
                case .ajustes: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .top) {
            VStack(spacing: 6) {
                if model.phase == .reconnecting {
                    banner("Reconectando ao computador…", color: .orange)
                }
                if let notice = model.notice {
                    banner(notice, color: .red)
                }
            }
            .padding(.top, 54)
            .animation(.easeInOut, value: model.notice)
        }
    }

    private var sectionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RemoteSection.allCases) { s in
                    Button {
                        section = s
                    } label: {
                        Label(s.title, systemImage: s.icon)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                section == s ? Color.accentColor : Color(.secondarySystemBackground),
                                in: Capsule()
                            )
                            .foregroundStyle(section == s ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.opacity(0.92), in: Capsule())
            .allowsHitTesting(false)
    }
}
