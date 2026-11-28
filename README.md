# hrpg

Servidor de mesa de RPG num arquivo só: API, banco SQLite e (em breve) SPA no
mesmo binário. Nasceu como o vertical de RPG dentro do kangen e agora é
aplicação independente — banco próprio, porta própria, deploy próprio, sem
nenhuma dependência do kangen (nem por path, nem por submodule).

## Rodar

```sh
cargo build --release
./target/release/hrpg-server
```

O primeiro run cria o banco em `~/.local/share/hrpg/hrpg.db`, aplica as
migrações, carrega o catálogo embutido (12 classes, 10 espécies, 16
antecedentes, 77 talentos, 688 itens, 393 magias, 573 monstros), cria os
projetos internos (`Notas`, `Mesa`) e a campanha inicial, e abre o navegador.

| Variável | Padrão | Para quê |
|---|---|---|
| `DATABASE_URL` | `~/.local/share/hrpg/hrpg.db` | arquivo do banco (SQLite) |
| `BIND_ADDR` | `127.0.0.1:8790` | endereço de escuta |
| `MEDIA_DIR` | `<dados>/media` | imagens enviadas |
| `APP_TOKEN` | — | exige Bearer token em `/api/v1` |
| `HRPG_NO_OPEN` | — | `1` = não abre o navegador no boot |

`hrpg-server --version` e `--help` respondem sem subir o servidor.

## Estrutura

| Pasta | O que é |
|---|---|
| `api/` | `hrpg`: rotas do RPG (catálogos, fichas, NPCs, encontros, combate, loot, tradução) |
| `crates/core/` | infraestrutura: config, estado, erros, helpers de banco, eventos do WebSocket |
| `crates/shared/` | tipos de domínio compartilhados entre API e servidor |
| `server/` | binário: boot, migrações, seed do catálogo, rotas de campanha/notas/canvas, auth, ws |
| `web/` | `@hrpg/web`: telas do RPG e a ficha (Svelte) |
| `tools/` | `rpg-flow.py`: exercita a API de ponta a ponta (82 passos) |
| `scripts/smoke.sh` | sobe um banco temporário e roda o `rpg-flow.py` |

## Estado da separação

Feito: banco, migrações, seed, boot, rotas e testes próprios; o app sobe sozinho
e passa os 82 passos do fluxo do RPG sem tocar no kangen.

Falta:

1. **SPA própria** — o `web/` hoje é a biblioteca de telas; falta o app Svelte
   (vite) que monta Mesa, Notas, Canvas e fichas sem Agenda, Plantas e perfil.
2. **Vocabulário** — o schema ainda usa nomes herdados: campanha é `projects`,
   NPC é `tasks`, sessão/nota é `journal_entries`. As tabelas têm de virar
   `campaigns`, `npcs`, `sessions`, `notes` — com migração dos dados.
3. **Distribuição** — workflow de release próprio (Linux/macOS/Windows),
   `/baixar` e documentação para quem chega de fora.

## Testes

```sh
cargo test                 # unidade
bash scripts/smoke.sh      # ponta a ponta (banco temporário)
```
