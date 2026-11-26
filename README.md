# kangen-rpg

Vertical do RPG (perfil `dnd`) extraído do kangen.

Este repo evolui a ficha, a Mesa, o bestiário, os catálogos e o combate de
forma independente. O kangen continua sendo o ponto de acesso: ele consome
este repo como submodule (`vendor/kangen-rpg`) e monta as rotas e as views
no mesmo binário e na mesma SPA.

## Estrutura

| Pasta | O que é |
|---|---|
| `api/` | `kangen-rpg`: rotas e tradução do RPG (14 módulos + `translate.rs`). O kangen monta com `merge(kangen_rpg::router())`. |
| `web/` | `@kangen/rpg`: telas do perfil dnd e a ficha (`sheet/*`, `autofill.ts`). Helpers de domínio e primitivos de UI ficam no `@kangen/core`. |

As dependências de infraestrutura vêm do núcleo do kangen por path
(`../../../crates/core` -> `kangen-core`, `../../../crates/shared` ->
`kangen-shared`). O crate `api/` não sobe servidor próprio nem tem migrações
próprias ainda (fase 1b).

## Fronteira

Fica no kangen (núcleo): projects, sections, tasks, categories, checklist,
comments, agenda/ics, journal, canvas, plantas, uploads, auth e WebSocket.

Vai para cá: catálogos dnd, characters, npc_sheets, combat, loot, monsters,
spells, classes/species/backgrounds/feats/items, encounter_monsters,
monster_spells, translate, e todo o vertical de UI do perfil `dnd`.

## Estado

Fase 1: backend extraído (rotas + tradução) e montado pelo kangen.
Fase 2: telas movidas para cá. O store fica no núcleo (decisão A), porque a UI
de núcleo lê catálogos e sessões (`Column`, `Journal`, `NoteEmbed`,
`CommandPalette`, `TaskModal`).

Fase 1b: migrações próprias em `api/migrations`, aplicadas em
`rpg._sqlx_migrations` pelo `kangen_rpg::migrate` no boot do kangen. Veja
`docs/RPG-MODULE.md` no repo do kangen para o plano completo.

## Build

Dentro do kangen, tudo compila junto (`cargo check -p kangen-server`).
Sozinho, o crate `api/` compila com
`cargo check --manifest-path api/Cargo.toml` — mas ele depende do checkout do
kangen ao lado, porque `kangen-core`/`kangen-shared` vêm por path.
