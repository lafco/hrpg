#!/usr/bin/env bash
#
# Build completo do hrpg: SPA (web) + servidor (backend), numa tacada só.
#
# Uso:
#   scripts/build.sh            # build de desenvolvimento (cargo build)
#   scripts/build.sh --release  # build de produção (cargo build --release)
#   scripts/build.sh --release --embed  # SPA embutida no binário (o que a
#                                       # release publica e o `install.sh`
#                                       # instala em ~/.local/bin)
#   scripts/build.sh --release --embed --janela  # + janela própria
#
# `--janela` acrescenta a feature `janela` (WebView nativo). No Linux ela exige
# as libs de sistema do `shell.nix`, então o script se re-executa dentro do
# `nix-shell` sozinho quando ele existe.
#
# O frontend precisa ser recompilado sempre que algo em `web/src` mudar: o
# backend apenas serve o que estiver em `web/dist`.
#
# Variáveis (via ambiente ou .env):
#   VITE_APP_TOKEN   token enviado pelo SPA (se vazio, usa APP_TOKEN do .env)
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source .env
  set +a
fi

# O Vite só enxerga variáveis com prefixo VITE_; espelha APP_TOKEN se preciso.
export VITE_APP_TOKEN="${VITE_APP_TOKEN:-${APP_TOKEN:-}}"

CARGO_FLAGS=()
FEATURES=()
for arg in "$@"; do
  case "$arg" in
    --release|release) CARGO_FLAGS+=(--release) ;;
    --embed) FEATURES+=(embed) ;;
    --janela) FEATURES+=(janela) ;;
    -h|--help)
      sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "argumento desconhecido: $arg" >&2
      exit 2
      ;;
  esac
done

# A janela no Linux linka WebKitGTK/GTK 3: sem o ambiente do `shell.nix` o
# `pkg-config` não acha as libs. Re-executa a si mesmo lá dentro (uma vez só:
# dentro do shell o `IN_NIX_SHELL` está definido).
if [[ " ${FEATURES[*]-} " == *" janela "* ]] && [[ "$(uname -s)" == Linux ]] \
   && [[ -z "${IN_NIX_SHELL:-}" ]] \
   && command -v nix-shell >/dev/null 2>&1 && [[ -f shell.nix ]]; then
  mapa=$(printf '%q ' "$0" "$@")
  echo "==> janela: entrando no nix-shell"
  exec nix-shell --run "$mapa"
fi

if [[ " ${FEATURES[*]-} " != "  " ]]; then
  CARGO_FLAGS+=(--features "$(IFS=,; echo "${FEATURES[*]}")")
fi

# No Linux o build com janela linka WebKitGTK/GTK 3. Sem as libs de
# desenvolvimento o cargo falha fundo no build script do `javascriptcore-rs-sys`
# ("failed to run custom build command for javascriptcore-rs-sys"), sem dizer o
# que instalar. Aqui a falta vira erro legível, antes de gastar tempo no npm.
if [[ " ${FEATURES[*]-} " == *" janela "* ]] && [[ "$(uname -s)" == Linux ]]; then
  faltando=()
  if ! command -v pkg-config >/dev/null 2>&1; then
    faltando+=("pkg-config (não encontrado no PATH)")
  else
    for modulo in javascriptcoregtk-4.1 webkit2gtk-4.1 gtk+-3.0 libsoup-3.0 dbus-1; do
      pkg-config --exists "$modulo" 2>/dev/null || faltando+=("$modulo")
    done
  fi
  if [[ ${#faltando[@]} -gt 0 ]]; then
    cat >&2 <<EOF
erro: build com --janela no Linux precisa das libs de desenvolvimento do WebKitGTK 4.1.
Faltando (pkg-config): ${faltando[*]}

Instale conforme a distro:
  NixOS/Nix     : nix-shell --run 'scripts/build.sh --release --embed --janela'
  Debian/Ubuntu : sudo apt install pkg-config libwebkit2gtk-4.1-dev libjavascriptcoregtk-4.1-dev libgtk-3-dev libsoup-3.0-dev libdbus-1-dev libssl-dev
  Fedora        : sudo dnf install pkgconf-pkg-config webkit2gtk4.1-devel javascriptcoregtk4.1-devel gtk3-devel libsoup3-devel dbus-devel openssl-devel
  Arch          : sudo pacman -S pkgconf webkit2gtk-4.1 gtk3 libsoup3 dbus openssl

Sem essas libs, rode sem --janela para compilar a versão que abre no navegador.
EOF
    exit 1
  fi
fi

if [[ ! -d web/node_modules ]]; then
  echo "==> web: npm install (dependências ausentes)"
  npm --prefix web install
fi

echo "==> web: npm run build"
npm --prefix web run build

echo "==> backend: cargo build -p hrpg-server ${CARGO_FLAGS[*]:-}"
cargo build -p hrpg-server "${CARGO_FLAGS[@]}"

profile="debug"
[[ " ${CARGO_FLAGS[*]:-} " == *" --release "* ]] && profile="release"
echo "OK: SPA em web/dist e binário em target/$profile/hrpg-server"
