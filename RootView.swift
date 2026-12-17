import SwiftUI

// MARK: - Raiz do app: duas áreas (Apresentações e Estúdio)

private enum Area: Hashable {
    case presentations, studio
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
        }
        .onAppear { area = lastArea == "studio" ? .studio : .presentations }
        .onChange(of: area) { _, new in lastArea = new == .studio ? "studio" : "presentations" }
    }
}
