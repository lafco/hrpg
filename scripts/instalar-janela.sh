#!/usr/bin/env bash
#
# Instala o hrpg com a janela própria (wry/WebKitGTK) numa máquina Linux,
# deixando o atalho do menu já apontando para outro servidor — por exemplo o
# seu PC pela URL HTTPS do Tailscale serve.
#
# Uso (na máquina de destino, com o Tailscale conectado na mesma tailnet):
#   curl -fsSL https://raw.githubusercontent.com/lafco/hrpg/main/scripts/instalar-janela.sh \
#     | bash -s -- https://daily.taildfed10.ts.net:8443
#
# O que faz:
#   1. clona o hrpg em ~/hrpg (ou atualiza o clone existente) e compila com
#      `--embed --janela` (no Nix o scripts/build.sh entra no nix-shell
#      sozinho; fora dele exige as libs do WebKitGTK 4.1 — veja o README);
#   2. empacota e roda o `install.sh`: binário em ~/.local/bin, ícone, atalho
#      e serviço do systemd --user;
#   3. troca o Exec do atalho para `hrpg-server --url <URL>`, então abrir
#      "hrpg" no menu carrega o servidor remoto (sem servidor local no meio).
#
# Sem a URL, instala a janela para o servidor local padrão (`--janela`).
# Variáveis: HRPG_DIR (padrão: ~/hrpg), HRPG_REPO (padrão: repo no GitHub).
set -euo pipefail

URL="${1:-}"
DIR="${HRPG_DIR:-$HOME/hrpg}"
REPO="${HRPG_REPO:-https://github.com/lafco/hrpg.git}"

if [[ -n "$URL" && ! "$URL" =~ ^https?:// ]]; then
  echo "URL inválida: $URL (precisa começar com http:// ou https://)" >&2
  exit 2
fi

if [[ -d "$DIR/.git" ]]; then
  echo "==> atualizando $DIR"
  git -C "$DIR" pull --ff-only
else
  echo "==> clonando $REPO em $DIR"
  git clone "$REPO" "$DIR"
fi

cd "$DIR"
scripts/build.sh --release --embed --janela
scripts/package.sh linux-x86_64

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
tar -xzf "$DIR/dist/hrpg-linux-x86_64.tar.gz" -C "$TMP"
bash "$TMP/hrpg-linux-x86_64/install.sh"

ATALHO="${XDG_DATA_HOME:-$HOME/.local/share}/applications/hrpg.desktop"
BIN="${HOME}/.local/bin/hrpg-server"
if [[ -n "$URL" ]]; then
  if [[ -f "$ATALHO" ]]; then
    sed -i "s|^Exec=.*|Exec=$BIN --url $URL|" "$ATALHO"
    command -v update-desktop-database >/dev/null 2>&1 &&
      update-desktop-database "$(dirname "$ATALHO")" 2>/dev/null || true
  fi
  echo
  echo "OK: abra \"hrpg\" no menu (o atalho aponta para $URL), ou rode:"
  echo "  $BIN --url $URL"
else
  echo
  echo "OK: abra \"hrpg\" no menu, ou rode: $BIN --janela"
fi
