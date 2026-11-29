# Apresenta — como instalar pelo Windows (sem Mac)

O GitHub compila o app num Mac virtual e gera o arquivo `Apresenta.ipa`. Depois o Sideloadly instala no iPad.

## Parte 1 — Compilar no GitHub (uma vez, ~10 min)

1. Descompacte este zip no Windows.
2. Entre em github.com → **New repository** → nome `apresenta` → **Public** (macOS é grátis em repositório público) → **Create repository**.
3. Na página do repositório: **uploading an existing file**. Arraste TODO o conteúdo da pasta descompactada (as pastas `.github`, `Apresenta`, `Config` e o arquivo `project.yml`). Confira que a pasta `.github` apareceu na lista. Clique **Commit changes**.
4. Aba **Actions** → se pedir, clique para habilitar → **Build IPA** → **Run workflow**.
5. Espere ficar verde (5–10 min). Abra a execução e baixe **Apresenta-ipa** em *Artifacts* (vem como zip: descompacte para obter `Apresenta.ipa`).

Se ficar vermelho: abra a execução, clique no passo que falhou (**Compilar**) e me mande as últimas linhas do texto.

## Parte 2 — Instalar no iPad com Sideloadly

1. Instale o **iTunes** e o **iCloud** baixados do site da Apple (não da Microsoft Store) e o **Sideloadly** (sideloadly.io).
2. Conecte o iPad por cabo e toque em **Confiar**.
3. No Sideloadly, arraste o `Apresenta.ipa`, digite seu Apple ID e clique **Start**.
4. No iPad: **Ajustes → Privacidade e Segurança → Modo Desenvolvedor → Ligar** (reinicia).
5. **Ajustes → Geral → VPN e Gerenciamento de Dispositivo →** seu Apple ID → **Confiar**.
6. Abra o Apresenta.

Com Apple ID grátis o app expira em 7 dias: é só repetir a Parte 2 com o mesmo `.ipa` (não precisa compilar de novo).

## Usar

Crie uma apresentação (+), adicione fotos/PDF/texto e notas, e músicas em **Música**. Conecte a TV (cabo USB-C → HDMI ou AirPlay) e toque em **Apresentar**. "TV conectada" em verde = segunda tela funcionando. O botão **Espelho** mostra só o slide em tela cheia se a TV apenas espelhar.

## Arquivos

`Apresenta/*.swift` (código), `project.yml` (descreve o projeto), `.github/workflows/build.yml` (receita de compilação), `Config/` (preenchida automaticamente).
