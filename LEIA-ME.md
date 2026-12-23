# Apresenta (apresentações + estúdio)

Um só app com duas áreas: **Apresentações** (slides, TV, música) e **Estúdio** (gravar, ao vivo, editar vídeo e áudio).

## Pastas
- Raiz: código do Apresenta (`.swift`), `project.yml`, `Assets.xcassets`, `.github/workflows/main.yml`
- `Estudio/`: código do Estúdio (precisa subir a pasta inteira)

## Transmissão ao vivo
Chaves/tokens ficam em `Estudio/LiveSecrets.swift` (mantenha o seu arquivo original se já tiver preenchido).

## Novidades da versão 2.1
- **Bíblia** (pasta `Biblia/`): Tradução Brasileira (1917), King James e Reina-Valera (1909), todas em domínio público. Busca por referência (João 3:16) ou palavras; adiciona versículos como slides.
- **Letras** (pasta `Letras/`): biblioteca própria (escrever, colar ou importar .txt); divide em slides por estrofe.
- **Backup** (pasta `Backup/`): exporta e importa apresentações (.apresenta), com fotos, vídeos e músicas.

Para atualizar o GitHub: envie as pastas `Biblia`, `Letras`, `Backup` e `Estudio`, e os arquivos `.swift` da raiz e `project.yml`.

## Versão 2.2: Remote (controle do iTunes/Música)
Pasta `Remote/` (antigo Remote Culto). Terceira área do app, ao lado de Apresentações e Estúdio.
Primeira conexão: iPhone/iPad e computador no mesmo Wi-Fi, iTunes (ou Música) aberto; no iTunes, botão Remote e digite o código de 4 dígitos que aparece no app.

## Versão 2.3: Gravar duplo + teleprompter (Estúdio)
Arquivos novos em `Estudio/`: `DualCapture.swift` e `DualCameraView.swift`. Mudou também `StudioHomeView.swift`.
Grava uma vez e gera dois vídeos: vertical 9:16 e horizontal 16:9 (recorte central, melhor em 4K). Teleprompter com velocidade, tamanho, modo Voz, espelho e contagem regressiva.
