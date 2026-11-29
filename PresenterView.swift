import SwiftUI

// MARK: - Modo apresentador (só no iPad; a TV mostra apenas o slide)

struct PresenterView: View {
    @Environment(PresenterModel.self) private var model
    @Environment(AudioEngine.self) private var audio
    @Environment(\.dismiss) private var dismiss

    @State private var notesSize: CGFloat = 28
    @State private var showMirror = false
    @State private var confirmEnd = false

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                topBar

                HStack(alignment: .top, spacing: 16) {
                    // Slide que está na TV
                    labelled("NA TELA", color: .red) {
                        SlideView(slide: model.currentSlide)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.red, lineWidth: 2))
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
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .gesture(
                                DragGesture(minimumDistance: 30).onEnded { value in
                                    if value.translation.width < -40 { model.next() }
                                    else if value.translation.width > 40 { model.previous() }
                                }
                            )
                    }

                    // Próximo slide + playlist
                    VStack(spacing: 12) {
                        labelled("PRÓXIMO", color: .secondary) {
                            Group {
                                if let next = model.nextSlide {
                                    SlideView(slide: next)
                                } else {
                                    ZStack {
                                        Color(.secondarySystemBackground)
                                        Text("Fim da apresentação")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.2)))
                        }
                        PlaylistPanel()
                    }
                    .frame(width: geo.size.width * 0.34)
                }
                .padding(16)
                .frame(height: geo.size.height * 0.52)

                Divider()
                notesArea
            }
        }
        .background { shortcuts }
        .fullScreenCover(isPresented: $showMirror) { MirrorFullscreenView() }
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
        HStack(spacing: 14) {
            Button(role: .destructive) {
                confirmEnd = true
            } label: {
                Label("Encerrar", systemImage: "xmark.circle.fill")
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(model.externalConnected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                Text(model.externalConnected ? "TV conectada" : "Sem tela externa")
                    .font(.subheadline)
            }

            Spacer()

            Button { model.previous() } label: {
                Image(systemName: "chevron.left").frame(width: 40, height: 28)
            }
            Text("\(model.index + 1) / \(model.slides.count)")
                .font(.headline)
                .monospacedDigit()
                .frame(minWidth: 70)
            Button { model.next() } label: {
                Image(systemName: "chevron.right").frame(width: 40, height: 28)
            }

            Spacer()

            Button {
                model.isBlack.toggle()
            } label: {
                Label(model.isBlack ? "Mostrar" : "Tela preta",
                      systemImage: model.isBlack ? "eye" : "eye.slash")
            }
            .tint(model.isBlack ? Color.red : Color.accentColor)

            Button {
                showMirror = true
            } label: {
                Label("Espelho", systemImage: "rectangle.on.rectangle")
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(elapsed(context.date))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
        .padding(16)
    }

    // MARK: Auxiliares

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
            Button("") { model.isBlack.toggle() }.keyboardShortcut("b", modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

// MARK: - Playlist de fundo (no modo apresentador)

struct PlaylistPanel: View {
    @Environment(AudioEngine.self) private var audio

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
                            .padding(.vertical, 6)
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
        .frame(maxHeight: .infinity)
    }
}
