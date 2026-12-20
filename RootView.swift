import SwiftUI

// MARK: - Raiz do app: duas áreas (Apresentações e Estúdio)

private enum Area: Hashable {
    case presentations, studio, remote
}

struct RootView: View {
    @AppStorage("lastArea") private var lastArea = "presentations"
    @State private var area: Area = .presentations

    var body: some View {
        TabView(selection: $area) {
            PresentationsHomeView()
                .tabItem { Label("Apresentações", systemImage: "play.rectangle.fill") }
                .tag(Area.presentations)

            StudioHomeView()
                .tabItem { Label("Estúdio", systemImage: "camera.aperture") }
                .tag(Area.studio)

            RemoteAreaView()
                .tabItem { Label("Remote", systemImage: "dot.radiowaves.left.and.right") }
                .tag(Area.remote)
        }
        .onAppear { switch lastArea {
            case "studio": area = .studio
            case "remote": area = .remote
            default: area = .presentations
            } }
        .onChange(of: area) { _, new in switch new {
            case .studio: lastArea = "studio"
            case .remote: lastArea = "remote"
            case .presentations: lastArea = "presentations"
            } }
    }
}
