import SwiftUI

// MARK: - Desenha um slide (imagem + texto opcional)

struct SlideView: View {
    let slide: Slide?
    var thumbnail = false
    var live = false        // true = tela principal / TV (vídeo toca de verdade)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let slide {
                    if slide.isVideo && live {
                        VideoPlayerView(player: VideoController.shared.player, fill: slide.fillScreen)
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        if let file = slide.imageFile ?? slide.posterFile,
                           let img = ImageStore.shared.image(file, thumbnail: thumbnail) {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: slide.fillScreen ? .fill : .fit)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                        }
                        if slide.isVideo {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: geo.size.height * 0.22))
                                .foregroundStyle(.white.opacity(0.85))
                                .shadow(color: .black.opacity(0.6), radius: 6)
                        }
                    }
                    if !slide.text.isEmpty {
                        let onImage = (slide.imageFile ?? slide.posterFile) != nil || slide.isVideo
                        Text(slide.text)
                            .font(.system(size: geo.size.height * (onImage ? 0.065 : 0.09), weight: .bold))
                            .minimumScaleFactor(0.3)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.85), radius: 6)
                            .padding(geo.size.width * 0.06)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: onImage ? .bottom : .center)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
}

// MARK: - O que aparece na TV

struct ExternalDisplayView: View {
    @Environment(PresenterModel.self) private var model

    var body: some View {
        ZStack {
            Color.black
            if let slide = model.currentSlide {
                SlideView(slide: slide, live: true)
                    .id(slide.id)
                    .transition(.opacity)
            }
            if model.isBlack {
                Color.black.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.currentSlide?.id)
        .animation(.easeInOut(duration: 0.3), value: model.isBlack)
        .ignoresSafeArea()
    }
}

// MARK: - Plano B: tela cheia no próprio iPad (para espelhamento simples)

/// Use quando a TV só espelha o iPad. Mostra somente o slide, em tela cheia.
/// Toque à direita = avançar, toque à esquerda = voltar, segurar 1,5 s = sair.
struct MirrorFullscreenView: View {
    @Environment(PresenterModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let slide = model.currentSlide, !model.isBlack {
                    SlideView(slide: slide)
                        .id(slide.id)
                        .transition(.opacity)
                }
                HStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.3)
                        .onTapGesture { model.previous() }
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { model.next() }
                }
            }
            .animation(.easeInOut(duration: 0.35), value: model.currentSlide?.id)
            .animation(.easeInOut(duration: 0.3), value: model.isBlack)
            .onLongPressGesture(minimumDuration: 1.5) { dismiss() }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}
