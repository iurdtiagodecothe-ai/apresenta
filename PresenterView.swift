import SwiftUI
import AVKit
import UniformTypeIdentifiers

// MARK: - Modo apresentador (só no iPad; a TV mostra apenas o slide)

struct PresenterView: View {
    @Environment(PresenterModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    @Environment(\.dismiss) private var dismiss

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var notesSize: CGFloat = 24
    @State private var confirmEnd = false

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                topBar

                if sizeClass == .compact {
                    compactStage(geo)
                } else {
                GeometryReader { stage in
                    HStack(alignment: .top, spacing: 14) {
                        // Slide que está na TV (grande)
                        labelled("NA TELA", color: .red) {
                            liveSlideCard
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .gesture(
                                    DragGesture(minimumDistance: 30).onEnded { value in
                                        if value.translation.width < -40 { model.next() }
                                        else if value.translation.width > 40 { model.previous() }
                                    }
                                )
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                        // Próximo slide (em cima) + lista de músicas (alta, embaixo)
                        VStack(spacing: 10) {
                            HStack(alignment: .top, spacing: 8) {
                                labelled("PRÓXIMO", color: .secondary) {
                                    previewTile(model.nextSlide, empty: "Fim")
                                }
                                labelled("DEPOIS", color: .secondary) {
                                    previewTile(model.afterNextSlide, empty: "Fim")
                                }
                            }
                            .frame(maxHeight: stage.size.height * 0.28)

                            PlaylistPanel()
                                .frame(maxHeight: .infinity)
                        }
                        .frame(width: stage.size.width * 0.36)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                Divider()
                notesArea
                    .frame(height: geo.size.height * 0.20)
                }
            }
        }
        .background { shortcuts }
        .confirmationDialog("Encerrar a apresentação?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Encerrar e parar a música", role: .destructive) { end() }
            Button("Continuar", role: .cancel) {}
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .statusBarHidden()
    }

    // MARK: Barra superior

    private var topBar: some View {
        HStack(spacing: sizeClass == .compact ? 8 : 14) {
            Button(role: .destructive) {
                confirmEnd = true
            } label: {
                Label("Encerrar", systemImage: "xmark.circle.fill")
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(model.externalConnected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                if sizeClass != .compact {
                    Text(model.externalConnected ? "TV conectada" : "Sem tela externa")
                        .font(.subheadline)
                }
            }

            AirPlayButton()
                .frame(width: 36, height: 36)
                .accessibilityLabel("AirPlay: escolher a TV")

            Spacer()

            Button { model.previous() } label: {
                Image(systemName: "chevron.left").frame(width: sizeClass == .compact ? 30 : 40, height: 28)
            }
            Text("\(model.index + 1) / \(model.slides.count)")
                .font(.headline)
                .monospacedDigit()
                .frame(minWidth: sizeClass == .compact ? 48 : 70)
            Button { model.next() } label: {
                Image(systemName: "chevron.right").frame(width: sizeClass == .compact ? 30 : 40, height: 28)
            }

            Spacer()

            Button {
                model.toggleBlack()
            } label: {
                Label(model.isBlack ? "Mostrar" : "Tela preta",
                      systemImage: model.isBlack ? "eye" : "eye.slash")
            }
            .tint(model.isBlack ? Color.red : Color.accentColor)

            if sizeClass != .compact {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsed(context.date))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.bordered)
        .labelStyle(AdaptiveLabelStyle(iconOnly: sizeClass == .compact))
        .padding(.horizontal, sizeClass == .compact ? 10 : 16)
        .padding(.vertical, 10)
    }

    private var liveSlideCard: some View {
        SlideView(slide: model.currentSlide, live: true)
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.red, lineWidth: 2))
                                .overlay(alignment: .bottom) {
                                    if model.currentSlide?.isVideo == true {
                                        VideoControls().padding(8)
                                    }
                                }
                                .overlay {
                                    if model.isBlack {
                                        ZStack {
                                            Color.black.opacity(0.75)
                                            Text("TELA PRETA NA TV")
                                                .font(.headline)
                                                .foregroundStyle(.white)
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
    }

    // MARK: iPhone: tudo numa coluna rolável

    private func compactStage(_ geo: GeometryProxy) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                labelled("NA TELA", color: .red) {
                    liveSlideCard
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: max(180, geo.size.height * 0.5))
                        .gesture(
                            DragGesture(minimumDistance: 30).onEnded { value in
                                if value.translation.width < -40 { model.next() }
                                else if value.translation.width > 40 { model.previous() }
                            }
                        )
                }
                HStack(alignment: .top, spacing: 8) {
                    labelled("PRÓXIMO", color: .secondary) {
                        previewTile(model.nextSlide, empty: "Fim")
                    }
                    labelled("DEPOIS", color: .secondary) {
                        previewTile(model.afterNextSlide, empty: "Fim")
                    }
                }
                PlaylistPanel()
                    .frame(height: 300)
                notesArea
                    .frame(height: 220)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
        }
    }

    // MARK: Notas (rodapé)

    private var notesArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("NOTAS", systemImage: "note.text")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button { notesSize = max(16, notesSize - 4) } label: { Text("A−") }
                Button { notesSize = min(64, notesSize + 4) } label: { Text("A+") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            ScrollView {
                let notes = model.currentSlide?.notes ?? ""
                Text(notes.isEmpty ? "Sem notas neste slide." : notes)
                    .font(.system(size: notesSize))
                    .foregroundStyle(notes.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(model.index)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: Auxiliares

    private func previewTile(_ slide: Slide?, empty: String) -> some View {
        Group {
            if let slide {
                SlideView(slide: slide)
            } else {
                ZStack {
                    Color(.secondarySystemBackground)
                    Text(empty)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.2)))
        .frame(maxWidth: .infinity)
    }

    private func labelled<Content: View>(
        _ title: String,
        color: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(color)
            content()
        }
    }

    private func elapsed(_ date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSince(model.startedAt)))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    private func end() {
        audio.stop()
        model.stop()
        dismiss()
    }

    /// Teclado ou controle remoto (clicker): setas, espaço, Page Up/Down, B = tela preta
    private var shortcuts: some View {
        Group {
            Button("") { model.next() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { model.next() }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { model.next() }.keyboardShortcut(.space, modifiers: [])
            Button("") { model.next() }.keyboardShortcut(.pageDown, modifiers: [])
            Button("") { model.previous() }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { model.previous() }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { model.previous() }.keyboardShortcut(.pageUp, modifiers: [])
            Button("") { model.toggleBlack() }.keyboardShortcut("b", modifiers: [])
            Button("") { VideoController.shared.toggle() }.keyboardShortcut("p", modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

// MARK: - Playlist de fundo (no modo apresentador)

struct PlaylistPanel: View {
    @Environment(AudioEngine.self) private var audio
    @Environment(DeckStore.self) private var store
    @Environment(PresenterModel.self) private var model
    @State private var importing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: audio.isPlaying ? "speaker.wave.2.fill" : "music.note")
                    .foregroundStyle(audio.isPlaying ? Color.green : Color.secondary)
                Text(audio.currentTrack?.name
                     ?? (audio.tracks.isEmpty ? "Sem músicas na playlist" : "Playlist parada"))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Button {
                    importing = true
                } label: {
                    Label("Adicionar", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                ProgressView(value: audio.progress)
            }

            HStack(spacing: 8) {
                Button { audio.previous() } label: { Image(systemName: "backward.fill") }
                Button { audio.togglePlay() } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").frame(width: 24)
                }
                Button { audio.next() } label: { Image(systemName: "forward.fill") }
                Button { audio.toggleRepeatOne() } label: {
                    Image(systemName: "repeat.1")
                        .foregroundStyle(audio.repeatOne ? Color.green : Color.accentColor)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.green, lineWidth: audio.repeatOne ? 2 : 0)
                )
                .accessibilityLabel("Repetir esta música")
                Button { audio.fadeOutAndPause() } label: {
                    Label("Fade", systemImage: "speaker.slash")
                }
                Slider(
                    value: Binding(
                        get: { Double(audio.volume) },
                        set: { audio.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(audio.tracks.enumerated()), id: \.element.id) { i, track in
                        Button {
                            audio.play(index: i)
                        } label: {
                            HStack {
                                Text(track.name).lineLimit(1)
                                Spacer()
                                if audio.currentIndex == i {
                                    Image(systemName: "waveform").foregroundStyle(.green)
                                }
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                guard let track = Media.importAudio(url) else { continue }
                audio.tracks.append(track)
                if let id = model.deck?.id {
                    store.mutate(id) { $0.tracks.append(track) }
                }
            }
        }
    }
}


/// Botão oficial do AirPlay: abre a lista de TVs e caixas de som da rede.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = true
        v.activeTintColor = .systemGreen
        v.tintColor = .systemBlue
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}


/// No iPhone os botões da barra mostram só o ícone, para caber na tela.
struct AdaptiveLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            Label(configuration)
        }
    }
}
