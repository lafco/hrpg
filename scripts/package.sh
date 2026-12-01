#!/usr/bin/env bash
#
# Empacota o hrpg para distribuir: binário + SPA embutida + o que cada sistema
# precisa para instalar sem compilar nada.
#
#   scripts/package.sh                     # alvo do sistema atual
#   scripts/package.sh linux-x86_64        # alvo explícito (artefato do CI)
#   scripts/package.sh windows-x86_64
#   scripts/package.sh macos-arm64
#
# Saída: dist/hrpg-<alvo>.tar.gz (Linux/macOS) ou dist/hrpg-<alvo>.zip
# (Windows), mais dist/SHA256SUMS.txt.
#
# O binário precisa existir antes: `cargo build --release -p hrpg-server
# --features embed` (a feature embute a SPA, então `npm run build` em `web/`
# também vem antes).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

alvo="${1:-}"
if [[ -z "$alvo" ]]; then
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) alvo=linux-x86_64 ;;
    Linux-aarch64) alvo=linux-arm64 ;;
    Darwin-arm64) alvo=macos-arm64 ;;
    Darwin-x86_64) alvo=macos-x86_64 ;;
    MINGW*|MSYS*|CYGWIN*) alvo=windows-x86_64 ;;
    *) echo "sistema não reconhecido; passe o alvo: linux-x86_64, windows-x86_64, macos-arm64" >&2; exit 2 ;;
  esac
fi

case "$alvo" in
  windows-*) binario="target/release/hrpg-server.exe" ;;
  *) binario="target/release/hrpg-server" ;;
esac

if [[ ! -f "$binario" ]]; then
  echo "binário ausente: $binario" >&2
  echo "rode: npm --prefix web run build && cargo build --release -p hrpg-server --features embed" >&2
  exit 1
fi

VERSAO="${HRPG_VERSION:-$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n1)}"
VERSAO="${VERSAO#v}"
STAGE="dist/hrpg-$alvo"
rm -rf "$STAGE"
mkdir -p "$STAGE" dist

if [[ "$alvo" == windows-* ]]; then
  cp "$binario" "$STAGE/hrpg.exe"
  # Ícone do atalho do Menu Iniciar/Área de Trabalho (o .exe não embute nada).
  cp deploy/hrpg.ico "$STAGE/hrpg.ico"

  # `start /min` abre o servidor minimizado e ele mesmo abre o navegador.
  cat > "$STAGE/hrpg.bat" <<'BAT'
@echo off
rem hrpg: sobe o servidor local e abre o navegador em http://127.0.0.1:8790
start "" /min "%~dp0hrpg.exe"
BAT

  # Alternativa sem nenhuma janela de console.
  cat > "$STAGE/hrpg.vbs" <<'VBS'
' hrpg sem janela: sobe o servidor local e abre o navegador.
Set shell = CreateObject("WScript.Shell")
shell.CurrentDirectory = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
shell.Run """" & shell.CurrentDirectory & "\hrpg.exe""", 0, False
VBS

  cat > "$STAGE/LEIA-ME.txt" <<TXT
hrpg $VERSAO
============

Mesa de RPG num executável: campanhas, fichas, bestiário, magias, encontros,
combate, notas e mapa mental. Um banco SQLite e a interface embutida. Não
precisa instalar Rust, Python, Node nem banco de dados.

INSTALAR
  1. Crie a pasta %LOCALAPPDATA%\Programs\hrpg e descompacte este zip nela.
  2. Dê duplo clique em hrpg.bat (ou hrpg.vbs, sem janela de console).
     Uma janela de console minimizada fica aberta enquanto o app roda.
  3. O navegador abre em http://127.0.0.1:8790.

  Para abrir com o Windows: tecle Win+R, digite  shell:startup  e ponha um
  atalho de hrpg.vbs nessa pasta.

ONDE FICAM OS DADOS
  Banco:    %LOCALAPPDATA%\hrpg\hrpg.db
  Imagens:  %LOCALAPPDATA%\hrpg\media

  Para guardar em outro lugar, defina antes de abrir:
    set DATABASE_URL=D:\hrpg\hrpg.db
    set MEDIA_DIR=D:\hrpg\media

ACESSAR DO CELULAR NA MESMA REDE
  O servidor escuta só em 127.0.0.1 (nada de fora alcança). Para abrir na rede
  local, defina um token — o app não tem contas de usuário:

    set BIND_ADDR=0.0.0.0:8790
    set APP_TOKEN=uma-senha-longa
    hrpg.exe

  Depois abra http://IP-DO-PC:8790 no celular e informe o token. Em rede
  aberta, prefira um túnel (Tailscale, WireGuard) a expor a porta.

REMOVER
  Feche a janela do console e apague a pasta hrpg (e, se quiser, os dados em
  %LOCALAPPDATA%\hrpg).
TXT

  # Zip: `zip` quando existe (Git Bash, WSL), senão PowerShell, senão Python.
  rm -f "dist/hrpg-$alvo.zip"
  if command -v zip >/dev/null 2>&1; then
    ( cd dist && zip -qr "hrpg-$alvo.zip" "hrpg-$alvo" )
  elif command -v powershell.exe >/dev/null 2>&1; then
    # Sem o `/*`: o zip precisa manter a pasta do pacote na raiz, que é o que
    # o instalador do Windows espera encontrar ao extrair. E `CreateFromDirectory`
    # em vez de `Compress-Archive`: o PowerShell 5.1 grava as entradas com "\",
    # o que quebra a extração fora do Windows (aconteceu até a 0.1.0).
    powershell.exe -NoProfile -Command \
      "Add-Type -AssemblyName System.IO.Compression.FileSystem; \
       [IO.Compression.ZipFile]::CreateFromDirectory( \
         (Resolve-Path 'dist/hrpg-$alvo').Path, \
         (Join-Path (Resolve-Path 'dist').Path 'hrpg-$alvo.zip'), \
         [IO.Compression.CompressionLevel]::Optimal, \$true)"
  else
    # `base_dir` mantém a pasta do pacote na raiz do zip: o instalador do
    # Windows espera uma única pasta para extrair.
    python3 -c "import shutil,sys; shutil.make_archive(sys.argv[1], 'zip', sys.argv[2], sys.argv[3])" \
      "dist/hrpg-$alvo" "dist" "hrpg-$alvo"
  fi
  pacote="dist/hrpg-$alvo.zip"
  rm -rf "$STAGE"
else
  if [[ "$alvo" == macos-* ]]; then
    cp "$binario" "$STAGE/hrpg"
  else
    cp "$binario" "$STAGE/hrpg-linux-x86_64"
  fi

  cp deploy/install.sh "$STAGE/install.sh"
  cp deploy/hrpg.desktop.in "$STAGE/hrpg.desktop"
  cp deploy/hrpg-server.service.in "$STAGE/hrpg-server.service"
  cp deploy/hrpg.svg "$STAGE/hrpg.svg"
  chmod +x "$STAGE/install.sh" 2>/dev/null || true
  chmod +x "$STAGE/hrpg-linux-x86_64" "$STAGE/hrpg" 2>/dev/null || true

  cat > "$STAGE/LEIA-ME.txt" <<TXT
hrpg $VERSAO
============

Mesa de RPG num executável: campanhas, fichas, bestiário, magias, encontros,
combate, notas e mapa mental. Um banco SQLite e a interface embutida. Não
precisa instalar Rust, Node nem banco.

INSTALAR
  ./install.sh                # binário + serviço do systemd --user
  ./install.sh --no-service   # só o binário (~/.local/bin/hrpg-server)
  ./install.sh --uninstall    # remove o que o script instalou

  Para rodar sem instalar nada:
    ./hrpg-linux-x86_64
  Ele cria o banco, sobe em http://127.0.0.1:8790 e abre o navegador.

ONDE FICAM OS DADOS
  Banco:    \${XDG_DATA_HOME:-~/.local/share}/hrpg/hrpg.db
  Imagens:  mesma pasta, em media/

  Para guardar em outro lugar:
    DATABASE_URL=/mnt/disco/hrpg.db MEDIA_DIR=/mnt/disco/media ./hrpg-linux-x86_64

ACESSAR DE OUTRO APARELHO
  O servidor escuta só em 127.0.0.1. Para abrir na rede local, defina um token:

    BIND_ADDR=0.0.0.0:8790 APP_TOKEN=uma-senha-longa ./hrpg-linux-x86_64

  Em rede aberta, prefira um túnel (Tailscale, WireGuard) a expor a porta.
TXT

  pacote="dist/hrpg-$alvo.tar.gz"
  tar -C dist -czf "$pacote" "hrpg-$alvo"
  rm -rf "$STAGE"
fi

( cd dist && sha256sum "hrpg-$alvo".* > /tmp/checksum-"$alvo" \
  && { [[ -f SHA256SUMS.txt ]] && grep -v "hrpg-$alvo" SHA256SUMS.txt || true; cat /tmp/checksum-"$alvo"; } \
    | sort -u > SHA256SUMS.txt && rm -f /tmp/checksum-"$alvo" )

ls -lh "$pacote"
echo "checksums: dist/SHA256SUMS.txt"
