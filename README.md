# hrpg

Servidor de mesa de RPG num arquivo só: API, banco SQLite e SPA no mesmo
binário. Nasceu como o vertical de RPG dentro do kangen e agora é
aplicação independente — banco próprio, porta própria, deploy próprio, sem
nenhuma dependência do kangen (nem por path, nem por submodule).

![Mesa](docs/img/primeira-tela.png)

| Ficha | Encontro | Bestiário |
|---|---|---|
| ![Ficha](docs/img/ficha.png) | ![Encontro](docs/img/encontro.png) | ![Bestiário](docs/img/bestiario.png) |

## Rodar

```sh
cargo build --release                     # só a API
cargo build --release --features embed    # API + SPA no mesmo arquivo (17 MB)
./target/release/hrpg-server
```

Com a feature `embed` o binário não precisa de nada ao lado: `npm run build` em
`web/` precisa ter rodado antes, porque o `dist` entra no executável. Sem ela, o
servidor procura a SPA em `web/dist` (ou em `STATIC_DIR`).

O primeiro run cria o banco em `~/.local/share/hrpg/hrpg.db`, aplica as
migrações, carrega o catálogo embutido (12 classes, 10 espécies, 16
antecedentes, 77 talentos, 688 itens, 393 magias, 573 monstros), cria os
projetos internos (`Notas`, `Mesa`) e a campanha inicial, e abre o navegador.

### Janela própria (em vez do navegador)

Com a feature `janela` o mesmo binário abre uma janela nativa (WebKitGTK no
Linux, WebView2 no Windows, WKWebView no macOS) carregando o mesmo SPA — não
existe uma segunda interface. No Linux ela exige as libs de sistema do
`shell.nix`:

```sh
scripts/build.sh --embed --janela         # entra no nix-shell sozinho
nix-shell --run './target/debug/hrpg-server --janela'
```

Se o `hrpg-server` já estiver no ar (serviço do systemd), a janela apenas
carrega `http://127.0.0.1:8790`; senão ela sobe o servidor no próprio processo e
fecha junto com a janela. O build padrão, sem a feature, continua abrindo no
navegador.

A janela não tem a barra do sistema: ela se move pelo grip fino no topo do SPA
(duplo clique maximiza) e se redimensiona pelas bordas de 6 px. `Alt+F4` fecha.
Plano e fases em [`docs/PLANO-APP-JANELA.md`](docs/PLANO-APP-JANELA.md).

## Instalar (sem compilar)

Cada release publica três pacotes com o binário, a SPA embutida e o que o
sistema precisa para instalar:

| Pacote | Conteúdo |
|---|---|
| `hrpg-linux-x86_64.tar.gz` | binário, `install.sh`, unit do systemd, atalho, LEIA-ME |
| `hrpg-macos-arm64.tar.gz` | binário, `install.sh`, atalho, LEIA-ME |
| `hrpg-windows-x86_64.zip` | `hrpg.exe`, `hrpg.bat`, `hrpg.vbs`, LEIA-ME |

Linux/macOS:

```sh
tar -xzf hrpg-linux-x86_64.tar.gz
cd hrpg-linux-x86_64
./install.sh                # binário em ~/.local/bin + serviço do systemd --user
./install.sh --no-service   # só o binário
./install.sh --uninstall    # remove o que o script instalou (dados ficam)
```

Windows: descompacte o zip em `%LOCALAPPDATA%\Programs\hrpg` e abra
`hrpg.bat` (ou `hrpg.vbs`, sem console). O `scripts/install-windows.ps1` faz
isso e cria os atalhos:

```powershell
irm https://raw.githubusercontent.com/lafco/hrpg/main/scripts/install-windows.ps1 | iex
```

O app escuta em `http://127.0.0.1:8790` e abre o navegador no primeiro run.
Banco e imagens ficam em `~/.local/share/hrpg` (Linux) ou
`%LOCALAPPDATA%\hrpg` (Windows); a desinstalação não toca neles.

| Variável | Padrão | Para quê |
|---|---|---|
| `DATABASE_URL` | `~/.local/share/hrpg/hrpg.db` | arquivo do banco (SQLite) |
| `BIND_ADDR` | `127.0.0.1:8790` | endereço de escuta |
| `MEDIA_DIR` | `<dados>/media` | imagens enviadas |
| `APP_TOKEN` | — | exige Bearer token em `/api/v1` |
| `HRPG_NO_OPEN` | — | `1` = não abre o navegador no boot |
| `HRPG_JANELA` | — | `1` = abre a janela própria (exige `--features janela`) |
| `BACKUP_DIR` | `<dados>/backups` | onde o backup diário grava |
| `BACKUP_KEEP` | `14` | quantos backups manter |
| `HRPG_NO_BACKUP` | — | `1` = desliga o backup diário |

O servidor faz `VACUUM INTO` no boot e a cada 24 h — cópia consistente do
arquivo SQLite sem parar o serviço, no Linux e no Windows. `.env.example` lista
todas as variáveis.

`hrpg-server --version` e `--help` respondem sem subir o servidor.

## Estrutura

| Pasta | O que é |
|---|---|
| `api/` | `hrpg`: rotas do RPG (catálogos, fichas, NPCs, encontros, combate, loot, tradução) |
| `crates/core/` | infraestrutura: config, estado, erros, helpers de banco, eventos do WebSocket |
| `crates/shared/` | tipos de domínio compartilhados entre API e servidor |
| `server/` | binário: boot, migrações, seed do catálogo, rotas de campanha/notas/canvas, auth, ws |
| `web/` | SPA (Vite + Svelte 5): Mesa, fichas, encontros, notas e canvas |
| `scripts/build.sh` | SPA + servidor numa tacada (`--release`, `--embed`, `--janela`) |
| `scripts/ui-check.sh` | dirige a SPA no Chrome headless e fotografa cada tela |
| `tools/` | `rpg-flow.py`: exercita a API de ponta a ponta (82 passos) |
| `scripts/smoke.sh` | sobe um banco temporário e roda o `rpg-flow.py` |

## Trazer dados do kangen

O acervo que hoje está no banco do kangen entra com um script, que traduz o
vocabulário antigo (`projects` → `campaigns`, `tasks` → `cards`,
`journal_entries` → `notes`) e só leva conteúdo de RPG: campanhas de perfil
`dnd` mais os containers `Mesa` e `Notas`, com as seções, cards, sessões,
vínculos, canvas, fichas de NPC, encontros e combate delas.

```sh
# 1. o destino precisa ter passado por um boot (migrações + catálogo)
./target/release/hrpg-server     # cria ~/.local/share/hrpg/hrpg.db; Ctrl-C depois

# 2. importa (idempotente por id; `--atualizar-catalogo` traz a tradução do
#    bestiário e das magias que já existe na origem)
python3 tools/import-arquivo.py ~/.local/share/kangen/kangen.db \
    ~/.local/share/hrpg/hrpg.db --atualizar-catalogo

# 3. as imagens são arquivos: copie junto
cp ~/.local/share/kangen/media/* ~/.local/share/hrpg/media/
```

Use uma cópia da origem (`~/.local/share/kangen/backups/`) ou um `VACUUM INTO`
se o kangen estiver rodando. O script só lê a origem.

## Estado da separação

Feito:

- **Banco e servidor próprios** — migrações, seed do catálogo, boot, auth, ws e
  as rotas de campanha/notas/canvas.
- **SPA própria** — `web/` é uma app Vite: sidebar com `Notas · Mesa · Canvas ·
  campanhas`, sem Agenda, sem Plantas, sem seletor de perfil e sem o modo `hrpg`
  do kangen.
- **Vocabulário** — `campaigns`, `cards`, `notes` e `note_links`, com o
  código acompanhando; sem perfil, calendário, plantas,
  coluna Done, balões, categorias nem editor de vencimento herdados.
- **Dados** — acervo do kangen importado com `tools/import-arquivo.py`
  (4 campanhas, 194 cards, 60 vínculos de nota, 22 fichas de NPC, 117 monstros
  de encontro, 2 canvas) e conferido no banco.
- **Testes** — 82 passos de API (`scripts/smoke.sh`) e 26 passos de interface
  no navegador (`scripts/ui-check.sh`), ambos contra banco descartável e os
  dois rodando no CI.
- **Instaladores** — zip/tar.gz com `install.sh`, unit do systemd, atalho e
  ícone; releases publicadas em repositório público.

Falta:

1. **Instalador com UI** (Inno/NSIS no Windows, `.deb`/AppImage no Linux) e
   assinatura de código — hoje é zip/tar.gz + script.

## Testes

```sh
cargo test                        # unidade (Rust)
cd web && npm test                # unidade (ficha, catálogos)
bash scripts/smoke.sh             # API de ponta a ponta (banco temporário)
nix shell nixpkgs#chromium -c CHROME=chromium bash scripts/ui-check.sh  # SPA no Chrome
cd web && npm run check           # svelte-check + tsc
```

O `ui-check.sh` precisa de Chrome/Chromium e de Node 22+ (usa o `WebSocket`
global para falar CDP sem dependência). O build e os testes rodam no Node 20.

## Licença

MIT — veja [`LICENSE`](LICENSE).
