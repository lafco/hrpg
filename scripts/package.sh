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

# A janela própria é uma feature de compilação: um binário sem ela (build sem
# `--features janela`) só abre no navegador. O próprio `--help` diz se a build
# tem a janela, então é ele que decide como os lançadores e o LEIA-ME saem.
# A linha começa em `--janela` (com espaço depois): a variável `HRPG_JANELA`
# também cita `--janela`, mas não começa com ela.
JANELA=""
if "$binario" --help 2>/dev/null | grep -q '^--janela '; then
  JANELA=1
fi

if [[ "$alvo" == windows-* ]]; then
  cp "$binario" "$STAGE/hrpg.exe"
  # Ícone do atalho do Menu Iniciar/Área de Trabalho (o .exe não embute nada).
  cp deploy/hrpg.ico "$STAGE/hrpg.ico"

  # `start /min` abre o servidor minimizado; com a janela, é ela que aparece e
  # o console fica só de fundo.
  if [[ -n "$JANELA" ]]; then
    cat > "$STAGE/hrpg.bat" <<'BAT'
@echo off
rem hrpg: sobe o servidor local e abre a janela do app
start "" /min "%~dp0hrpg.exe" --janela
BAT
  else
    cat > "$STAGE/hrpg.bat" <<'BAT'
@echo off
rem hrpg: sobe o servidor local e abre o navegador em http://127.0.0.1:8790
start "" /min "%~dp0hrpg.exe"
BAT
  fi

  # Alternativa sem nenhuma janela de console.
  if [[ -n "$JANELA" ]]; then
    cat > "$STAGE/hrpg.vbs" <<'VBS'
' hrpg sem janela de console: sobe o servidor e abre a janela do app.
Set shell = CreateObject("WScript.Shell")
shell.CurrentDirectory = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
shell.Run """" & shell.CurrentDirectory & "\hrpg.exe"" --janela", 0, False
VBS
  else
    cat > "$STAGE/hrpg.vbs" <<'VBS'
' hrpg sem janela: sobe o servidor local e abre o navegador.
Set shell = CreateObject("WScript.Shell")
shell.CurrentDirectory = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
shell.Run """" & shell.CurrentDirectory & "\hrpg.exe""", 0, False
VBS
  fi

  # O que o atalho e os lançadores fazem depende de a build ter a janela.
  if [[ -n "$JANELA" ]]; then
    ABRE_APP="abre a janela do app"
    SEM_INSTALAR="Para rodar sem instalar nada: duplo clique em hrpg.bat (o console
  fica minimizado e a janela do app abre por cima) ou em hrpg.vbs (sem
  janela de console nenhuma)."
  else
    ABRE_APP="abre o app no navegador"
    SEM_INSTALAR="Para rodar sem instalar nada: duplo clique em hrpg.bat (uma janela de
  console minimizada fica aberta) ou em hrpg.vbs (sem janela nenhuma); a
  interface abre no navegador, em http://127.0.0.1:8790."
  fi

  cat > "$STAGE/LEIA-ME.txt" <<TXT
hrpg $VERSAO
============

Mesa de RPG num executável: campanhas, fichas, bestiário, magias, encontros,
combate, notas e mapa mental. Um banco SQLite e a interface embutida. Não
precisa instalar Rust, Python, Node nem banco de dados.

INSTALAR
  1. Crie a pasta %LOCALAPPDATA%\Programs\hrpg e descompacte este zip nela.
  2. Dê duplo clique em hrpg.bat (ou hrpg.vbs, sem janela de console): ele
     $ABRE_APP.

  Para abrir com o Windows: tecle Win+R, digite  shell:startup  e ponha um
  atalho de hrpg.vbs nessa pasta.

  $SEM_INSTALAR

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
  Feche o app (a janela do app ou do console) e apague a pasta hrpg (e, se
  quiser, os dados em %LOCALAPPDATA%\hrpg).
TXT

  # Zip: `zip` e Python gravam separador `/`; o PowerShell 5.1 roda no .NET
  # Framework, que grava `\` e deixa o pacote só abrível no Windows — por isso
  # ele é o último recurso.
  rm -f "dist/hrpg-$alvo.zip"
  if command -v zip >/dev/null 2>&1; then
    ( cd dist && zip -qr "hrpg-$alvo.zip" "hrpg-$alvo" )
  elif PY="$(command -v python3 || command -v python)"; then
    # `base_dir` mantém a pasta do pacote na raiz do zip.
    "$PY" -c "import shutil,sys; shutil.make_archive(sys.argv[1], 'zip', sys.argv[2], sys.argv[3])" \
      "dist/hrpg-$alvo" "dist" "hrpg-$alvo"
  else
    echo "aviso: sem zip nem Python; usando PowerShell 5.1, que grava \\\\ nos nomes" >&2
    powershell.exe -NoProfile -Command \
      "Add-Type -AssemblyName System.IO.Compression.FileSystem; \
       [IO.Compression.ZipFile]::CreateFromDirectory( \
         (Resolve-Path 'dist/hrpg-$alvo').Path, \
         (Join-Path (Resolve-Path 'dist').Path 'hrpg-$alvo.zip'), \
         [IO.Compression.CompressionLevel]::Optimal, \$true)"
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
  # `@ARGS@` do .desktop vira `--janela` quando o binário tem a janela; o
  # `install.sh` só troca o `@BIN@` e limpa o resto.
  sed "s|@ARGS@|$([[ -n "$JANELA" ]] && echo --janela)|g; s| *$||" \
    deploy/hrpg.desktop.in > "$STAGE/hrpg.desktop"
  cp deploy/hrpg-server.service.in "$STAGE/hrpg-server.service"
  cp deploy/hrpg.svg "$STAGE/hrpg.svg"
  chmod +x "$STAGE/install.sh" 2>/dev/null || true
  chmod +x "$STAGE/hrpg-linux-x86_64" "$STAGE/hrpg" 2>/dev/null || true

  # Como o app aparece quando é aberto à mão, conforme a build.
  if [[ -n "$JANELA" ]]; then
    ABRE_APP="ele cria o banco, sobe em http://127.0.0.1:8790 e abre a janela do app
  (o atalho do menu faz o mesmo; fechar a janela encerra o processo)"
  else
    ABRE_APP="ele cria o banco, sobe em http://127.0.0.1:8790 e abre o navegador"
  fi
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
  $ABRE_APP.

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
