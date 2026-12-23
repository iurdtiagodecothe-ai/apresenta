import SwiftUI
import AVFoundation
import UIKit

// MARK: - Gravar duplo (vertical + horizontal) com teleprompter

struct DualCameraView: View {
    /// Chamado quando o usuário quer continuar a edição no Estúdio (recebe uma cópia do vídeo vertical).
    var onEdit: ((URL) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(LyricsStore.self) private var lyrics

    @State private var capture = DualCapture()

    @AppStorage("dual.script") private var script =
        "Escreva ou cole o seu texto em Texto.\n\nEle vai rolar aqui, sobre a imagem da câmera, enquanto você grava. Olhe para a lente e leia no seu ritmo."
    @AppStorage("dual.speed") private var speed = 11
    @AppStorage("dual.font") private var fontSize = 34.0
    @AppStorage("dual.voice") private var voiceMode = false
    @AppStorage("dual.mirror") private var mirror = false
    @AppStorage("dual.align") private var alignRaw = "center"
    @AppStorage("dual.color") private var colorRaw = "white"
    @AppStorage("dual.countdown") private var countdown = 3
    @AppStorage("dual.autoscroll") private var autoScroll = true
    @AppStorage("dual.showText") private var showText = true
    @AppStorage("dual.vertical") private var wantVertical = true
    @AppStorage("dual.horizontal") private var wantHorizontal = true
    @AppStorage("dual.photos") private var saveToPhotos = true
    @AppStorage("dual.quality") private var qualityRaw = DualQuality.uhd.rawValue

    @State private var running = false
    @State private var offset: CGFloat = 0
    @State private var textHeight: CGFloat = 0
    @State private var speakingUntil = Date.distantPast
    @State private var counting: Int?
    @State private var showEditor = false
    @State private var showSettings = false

    private let tick = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    init(onEdit: ((URL) -> Void)? = nil) {
        self.onEdit = onEdit
    }

    private var textColor: Color {
        switch colorRaw {
        case "yellow": return Color(red: 1, green: 0.92, blue: 0.35)
        case "green": return Color(red: 0.55, green: 1, blue: 0.6)
        default: return .white
        }
    }

    private var textAlignment: TextAlignment {
        switch alignRaw {
        case "left": return .leading
        default: return .center
        }
    }

    // MARK: Corpo

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                previews
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { teleprompter }
                controls
            }

            if let n = counting {
                Text("\(n)")
                    .font(.system(size: 140, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(radius: 10)
                    .transition(.scale)
            }

            if capture.processing {
                ZStack {
                    Color.black.opacity(0.65).ignoresSafeArea()
                    ProgressView("Preparando o vertical e o horizontal…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }

            if capture.denied {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.largeTitle)
                    Text("Libere a câmera para o Apresenta em Ajustes do aparelho.")
                        .multilineTextAlignment(.center)
                    Button("Fechar") { dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding(30)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }

            if let msg = capture.message {
                VStack {
                    Text(msg)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.black.opacity(0.8), in: Capsule())
                        .padding(.top, 60)
                    Spacer()
                }
                .task(id: msg) {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    if capture.message == msg { capture.message = nil }
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .task {
            capture.quality = DualQuality(rawValue: qualityRaw) ?? .uhd
            await capture.start()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            capture.stop()
        }
        .onReceive(tick) { _ in advance() }
        .onChange(of: qualityRaw) { _, new in capture.setQuality(DualQuality(rawValue: new) ?? .uhd) }
        .onPreferenceChange(TeleprompterHeightKey.self) { textHeight = $0 }
        .sheet(isPresented: $showEditor) {
            ScriptEditor(text: $script, songs: lyrics.songs)
        }
        .sheet(isPresented: $showSettings) { settings }
        .sheet(isPresented: Binding(
            get: { !capture.results.isEmpty },
            set: { if !$0 { capture.results = [] } }
        )) { resultSheet }
    }

    // MARK: Barra de cima

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.15), in: Circle())
            }
            .disabled(capture.isRecording || capture.processing)

            Spacer()

            if capture.isRecording {
                HStack(spacing: 6) {
                    Circle().fill(.red).frame(width: 10, height: 10)
                    Text(timeText(capture.elapsed))
                        .font(.headline.monospacedDigit())
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.red.opacity(0.25), in: Capsule())
            } else {
                Text(capture.quality == .uhd ? "4K" : "1080p")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.15), in: Capsule())
            }

            Spacer()

            Button { capture.flip() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.15), in: Circle())
            }
            .disabled(capture.isRecording)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    // MARK: Prévias (em pé e deitado)

    private var previews: some View {
        GeometryReader { g in
            let landscape = g.size.width > g.size.height
            let sizes = frameSizes(in: g.size, landscape: landscape)
            Group {
                if landscape {
                    HStack(spacing: 14) {
                        previewFrame("Em pé 9:16", size: sizes.vertical, enabled: wantVertical)
                        previewFrame("Deitado 16:9", size: sizes.horizontal, enabled: wantHorizontal)
                    }
                } else {
                    VStack(spacing: 12) {
                        previewFrame("Em pé 9:16", size: sizes.vertical, enabled: wantVertical)
                        previewFrame("Deitado 16:9", size: sizes.horizontal, enabled: wantHorizontal)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func frameSizes(in size: CGSize, landscape: Bool) -> (vertical: CGSize, horizontal: CGSize) {
        let gap: CGFloat = 14
        if landscape {
            var vH = size.height
            var vW = vH * 9 / 16
            var hW = size.width - vW - gap
            var hH = hW * 9 / 16
            if hH > size.height {
                hH = size.height
                hW = hH * 16 / 9
            }
            if vW + hW + gap > size.width {
                vW = max(40, size.width - hW - gap)
                vH = vW * 16 / 9
            }
            return (CGSize(width: vW, height: vH), CGSize(width: hW, height: hH))
        }
        let avail = size.height - gap
        var vH = avail * 0.58
        var vW = vH * 9 / 16
        var hH = avail * 0.42
        var hW = hH * 16 / 9
        let maxW = size.width - 24
        if hW > maxW {
            hW = maxW
            hH = hW * 9 / 16
        }
        if vW > maxW {
            vW = maxW
            vH = vW * 16 / 9
        }
        return (CGSize(width: vW, height: vH), CGSize(width: hW, height: hH))
    }

    private func previewFrame(_ title: String, size: CGSize, enabled: Bool) -> some View {
        DualPreview(capture: capture)
            .frame(width: max(10, size.width), height: max(10, size.height))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.9), lineWidth: 2))
            .shadow(color: .white.opacity(0.25), radius: 8)
            .overlay(alignment: .bottomLeading) {
                Text(enabled ? title : "\(title) · não salva")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
            .opacity(enabled ? 1 : 0.4)
    }

    // MARK: Teleprompter

    private var teleprompter: some View {
        GeometryReader { geo in
            Text(script)
                .font(.system(size: fontSize, weight: .bold))
                .lineSpacing(fontSize * 0.25)
                .multilineTextAlignment(textAlignment)
                .foregroundStyle(textColor)
                .shadow(color: .black.opacity(0.95), radius: 5)
                .shadow(color: .black.opacity(0.7), radius: 2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .frame(width: geo.size.width, alignment: textAlignment == .center ? .center : .leading)
                .background(
                    GeometryReader { inner in
                        Color.clear.preference(key: TeleprompterHeightKey.self, value: inner.size.height)
                    }
                )
                .offset(y: geo.size.height * 0.36 - offset)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .scaleEffect(x: mirror ? -1 : 1, y: 1)
        }
        .clipped()
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.14),
                    .init(color: .black, location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .opacity(showText ? 1 : 0)
        .allowsHitTesting(false)
    }

    private func advance() {
        if capture.micLevel > -38 { speakingUntil = Date().addingTimeInterval(0.7) }
        guard running else { return }
        if voiceMode && Date() > speakingUntil { return }
        offset += CGFloat(speed) * 2.5 / 60.0
        if textHeight > 0, offset > textHeight + 260 { running = false }
    }

    // MARK: Controles de baixo

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { voiceMode.toggle() } label: {
                    Label("Voz", systemImage: voiceMode ? "mic.fill" : "mic.slash")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(voiceMode ? Color.red.opacity(0.35) : Color.white.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 0)
                stepper("Vel \(speed)", minus: { speed = max(1, speed - 1) }, plus: { speed = min(40, speed + 1) })
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    Button { fontSize = max(18, fontSize - 4) } label: { Text("A−").font(.footnote.weight(.bold)) }
                    Button { fontSize = min(90, fontSize + 4) } label: { Text("A+").font(.footnote.weight(.bold)) }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.white.opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, 14)

            HStack(alignment: .center) {
                controlButton("Texto", "text.alignleft") { showEditor = true }
                controlButton("Ajustes", "slider.horizontal.3") { showSettings = true }
                Spacer(minLength: 0)
                Button { toggleRecord() } label: {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72)
                        if capture.isRecording {
                            RoundedRectangle(cornerRadius: 8).fill(.red).frame(width: 30, height: 30)
                        } else {
                            Circle().fill(.red).frame(width: 58, height: 58)
                        }
                    }
                }
                .disabled(capture.processing || counting != nil || capture.denied)
                Spacer(minLength: 0)
                controlButton(running ? "Pausar" : "Rolar", running ? "pause.fill" : "play.fill") {
                    running.toggle()
                }
                controlButton("Início", "arrow.up.to.line") {
                    running = false
                    offset = 0
                }
            }
            .padding(.horizontal, 14)
        }
        .foregroundStyle(.white)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private func stepper(_ title: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Button(action: minus) { Image(systemName: "minus") }
            Text(title).font(.footnote.weight(.semibold)).frame(minWidth: 56)
            Button(action: plus) { Image(systemName: "plus") }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.white.opacity(0.12), in: Capsule())
    }

    private func controlButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2)
            }
            .frame(width: 58)
        }
    }

    private func toggleRecord() {
        if capture.isRecording {
            capture.stopRecording()
            running = false
            return
        }
        guard wantVertical || wantHorizontal else {
            capture.message = "Escolha vertical, horizontal ou os dois em Ajustes."
            return
        }
        capture.wantVertical = wantVertical
        capture.wantHorizontal = wantHorizontal
        capture.saveToPhotos = saveToPhotos
        Task {
            if countdown > 0 {
                for n in stride(from: countdown, to: 0, by: -1) {
                    withAnimation { counting = n }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                counting = nil
            }
            capture.startRecording()
            if autoScroll && capture.isRecording { running = true }
        }
    }

    private func timeText(_ s: Double) -> String {
        let t = Int(max(0, s))
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    // MARK: Ajustes

    private var settings: some View {
        NavigationStack {
            Form {
                Section("Gravação") {
                    Picker("Qualidade", selection: $qualityRaw) {
                        ForEach(DualQuality.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Toggle("Salvar o vídeo vertical (9:16)", isOn: $wantVertical)
                    Toggle("Salvar o vídeo horizontal (16:9)", isOn: $wantHorizontal)
                    Toggle("Salvar nas Fotos", isOn: $saveToPhotos)
                }
                Section("Teleprompter") {
                    Toggle("Mostrar o texto", isOn: $showText)
                    Toggle("Começar a rolar ao gravar", isOn: $autoScroll)
                    Toggle("Espelhar o texto (vidro de teleprompter)", isOn: $mirror)
                    Picker("Alinhamento", selection: $alignRaw) {
                        Text("Centro").tag("center")
                        Text("Esquerda").tag("left")
                    }
                    Picker("Cor do texto", selection: $colorRaw) {
                        Text("Branco").tag("white")
                        Text("Amarelo").tag("yellow")
                        Text("Verde").tag("green")
                    }
                    Stepper("Contagem antes de gravar: \(countdown) s", value: $countdown, in: 0...10)
                }
                Section {
                    Text("O texto aparece só na tela: ele não entra no vídeo gravado. O botão Voz faz o texto rolar só enquanto você fala.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { showSettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Resultado

    private var resultSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(capture.results) { r in
                        HStack {
                            Image(systemName: r.target == .vertical ? "rectangle.portrait" : "rectangle")
                                .frame(width: 30)
                            Text(r.label)
                            Spacer()
                            ShareLink(item: r.url) {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }
                } footer: {
                    Text(saveToPhotos ? "Os vídeos já foram salvos nas Fotos." : "Os vídeos não foram salvos nas Fotos. Use o botão de compartilhar.")
                }
                if let vertical = capture.results.first(where: { $0.target == .vertical }), onEdit != nil {
                    Section {
                        Button {
                            let copy = URL.temporaryDirectory.appending(path: "edit-\(UUID().uuidString).mp4")
                            if (try? FileManager.default.copyItem(at: vertical.url, to: copy)) != nil {
                                capture.results = []
                                onEdit?(copy)
                                dismiss()
                            }
                        } label: {
                            Label("Editar o vertical no Estúdio", systemImage: "film.stack")
                        }
                    }
                }
            }
            .navigationTitle("Gravação pronta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { capture.results = [] }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Medida do texto

private struct TeleprompterHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Editor do texto

private struct ScriptEditor: View {
    @Binding var text: String
    let songs: [Song]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.system(size: 20))
                .padding(.horizontal, 10)
                .navigationTitle("Texto do teleprompter")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Colar") {
                            if let s = UIPasteboard.general.string { text += (text.isEmpty ? "" : "\n\n") + s }
                        }
                        Button("Limpar", role: .destructive) { text = "" }
                        if !songs.isEmpty {
                            Menu("Letras") {
                                ForEach(songs) { song in
                                    Button(song.title.isEmpty ? "Sem título" : song.title) {
                                        text += (text.isEmpty ? "" : "\n\n") + song.text
                                    }
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Pronto") { dismiss() }
                    }
                }
        }
    }
}

// MARK: - Prévia da câmera

final class DualPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    var angleProvider: (() -> CGFloat?)?
    private var timer: Timer?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        timer?.invalidate()
        timer = nil
        if window != nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                self?.applyAngle()
            }
            applyAngle()
        }
    }

    func applyAngle() {
        guard let angle = angleProvider?(),
              let c = previewLayer.connection,
              c.isVideoRotationAngleSupported(angle) else { return }
        if c.videoRotationAngle != angle { c.videoRotationAngle = angle }
    }

    deinit { timer?.invalidate() }
}

struct DualPreview: UIViewRepresentable {
    let capture: DualCapture

    func makeUIView(context: Context) -> DualPreviewView {
        let v = DualPreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = capture.session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.angleProvider = { [capture] in
            MainActor.assumeIsolated { capture.previewAngle }
        }
        return v
    }

    func updateUIView(_ uiView: DualPreviewView, context: Context) {}
}
