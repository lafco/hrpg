# hrpg

Servidor de mesa de RPG num arquivo só: API, banco SQLite e SPA no mesmo
binário. Nasceu como o vertical de RPG dentro do kangen e agora é
aplicação independente — banco próprio, porta própria, deploy próprio, sem
nenhuma dependência do kangen (nem por path, nem por submodule).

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
- **Dados** — acervo do kangen importado com `tools/import-arquivo.py`.
- **Testes** — 82 passos de API (`scripts/smoke.sh`) e 26 passos de interface
  no navegador (`scripts/ui-check.sh`), ambos contra banco descartável.

Falta:

1. **Publicação** — o repositório é privado: decidir se vira público ou se os
   pacotes vão para um `/baixar` do servidor, para o link da release funcionar
   para quem chega de fora.
2. **Verificação visual** — `scripts/ui-check.sh` precisa de Chrome/Chromium na
   máquina; a última passada foi antes do corte de vocabulário.
3. **Instalador com UI** (Inno/NSIS no Windows, `.deb`/AppImage no Linux) e
   assinatura de código — hoje é zip/tar.gz + script.
4. **Limpeza no kangen** — as tabelas `dnd_*` continuam lá, com os dados; só
   saem depois de o acervo importado aqui estar validado no uso.

## Testes

```sh
cargo test                        # unidade (Rust)
cd web && npm test                # unidade (ficha, catálogos)
bash scripts/smoke.sh             # API de ponta a ponta (banco temporário)
bash scripts/ui-check.sh          # SPA no Chrome headless (26 passos)
cd web && npm run check           # svelte-check + tsc
```
