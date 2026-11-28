#!/usr/bin/env python3
"""Traz um acervo do kangen (schema antigo) para o banco deste app.

Lê o `.db` de origem em modo somente-leitura e escreve no destino já migrado.
O vocabulário antigo é traduzido no caminho:

    projects        -> campaigns     (só as de RPG: perfil dnd, is_mesa, is_journal)
    tasks           -> cards         (project_id -> campaign_id,
                                      campaign_id -> campaign_tag_id)
    journal_entries -> notes
    journal_links   -> note_links    (entry_id -> note_id, task_id -> card_id)
    task_categories -> card_categories
    monsters/spells -> campaign_id vira campaign_tag_id

Uso:
    python3 tools/import-arquivo.py ORIGEM.db DESTINO.db
    python3 tools/import-arquivo.py ORIGEM.db DESTINO.db --so-campanha "Ghost of Saltmarsh"
    python3 tools/import-arquivo.py ORIGEM.db DESTINO.db --atualizar-catalogo

`--atualizar-catalogo` copia tradução, notas, cor e retrato das fichas de
catálogo (monstros e magias do livro) por (source, name): é o trabalho de
tradução que já existe no banco antigo e não vem do seed.

O destino precisa ter passado pelo menos um boot do app (migrações + seed).
O import é idempotente por id: rodar de novo não duplica, atualiza.
"""
import argparse
import sqlite3
import sys
import uuid

parser = argparse.ArgumentParser()
parser.add_argument("origem")
parser.add_argument("destino")
parser.add_argument("--so-campanha", default=None, help="importa só esta campanha (pelo nome)")
parser.add_argument("--atualizar-catalogo", action="store_true")
args = parser.parse_args()

origem = sqlite3.connect(f"file:{args.origem}?mode=ro", uri=True)
origem.row_factory = sqlite3.Row
destino = sqlite3.connect(args.destino)
destino.row_factory = sqlite3.Row
destino.execute("PRAGMA foreign_keys = ON")

def colunas(conexao, tabela):
    return [linha["name"] for linha in conexao.execute(f"PRAGMA table_info({tabela})")]

def copia(tabela_origem, tabela_destino, mapa, where=""):
    """Copia linha a linha, traduzindo nome de coluna em `mapa`.

    `mapa` também serve para renomear: {coluna_origem: coluna_destino}. Colunas
    sem entrada no mapa não vão.
    """
    origem_cols = colunas(origem, tabela_origem)
    destino_cols = colunas(destino, tabela_destino)

    # Nomes de coluna que mudaram de vocabulário entre os schemas.
    apelidos = {
        "task_id": "card_id",
        "entry_id": "note_id",
        "project_id": "campaign_id",
        "parent_id": "parent_card_id",
        "is_journal": "is_notes",
    }

    def alvo(coluna):
        if coluna in mapa:
            return mapa[coluna]
        if coluna in destino_cols:
            return coluna
        return apelidos.get(coluna)

    usadas = [(c, alvo(c)) for c in origem_cols if alvo(c) in destino_cols]
    selecionadas = [c for c, _ in usadas]
    alvo = [d for _, d in usadas]

    sql_origem = f"SELECT {', '.join(selecionadas)} FROM {tabela_origem} {where}"
    linhas = origem.execute(sql_origem).fetchall()

    marcadores = ", ".join("?" for _ in alvo)
    valores = []
    for linha in linhas:
        registro = []
        for coluna in selecionadas:
            valor = linha[coluna]
            if coluna in ("project_id", "campaign_id", "id") and valor in mapa_campanha:
                valor = mapa_campanha[valor]
            registro.append(valor)
        valores.append(tuple(registro))

    sql_destino = (
        f"INSERT INTO {tabela_destino} ({', '.join(alvo)}) VALUES ({marcadores}) "
        f"ON CONFLICT(id) DO UPDATE SET "
        + ", ".join(f"{c} = excluded.{c}" for c in alvo if c != "id")
    )
    # Vínculo pode apontar para algo que ficou fora do import (uma
    # ficha de campanha que não veio, um monstro homebrew de outra campanha):
    # a linha é pulada em vez de derrubar o import inteiro.
    gravadas, puladas = 0, 0
    for valor in valores:
        try:
            destino.execute(sql_destino, valor)
            gravadas += 1
        except sqlite3.IntegrityError:
            puladas += 1
    print(f"{tabela_destino:<20} {gravadas:>5} linhas" + (f"   ({puladas} sem referência)" if puladas else ""))
    return linhas

# --- campanhas -------------------------------------------------------------
alvo_campanha = None
if args.so_campanha:
    linha = origem.execute(
        "SELECT id FROM projects WHERE lower(name) = lower(?)", (args.so_campanha,)
    ).fetchone()
    if not linha:
        sys.exit(f"campanha não encontrada na origem: {args.so_campanha}")
    alvo_campanha = linha["id"]

so_campanha = f"AND id = '{alvo_campanha}'" if alvo_campanha else ""

# O destino já nasce com as linhas internas (Notas e Mesa) criadas no boot.
# Elas são as mesmas do acervo de origem, então o import casa os ids em vez de
# tentar inserir duplicata (o índice único de `is_mesa` barraria).
def literal_blob(valor):
    return f"x'{valor.hex()}'" if isinstance(valor, bytes) else f"'{valor}'"

mapa_campanha = {}
for marca in ("is_mesa", "is_notes"):
    # na origem o container de Notas ainda se chama `is_journal`
    coluna_origem = "is_journal" if marca == "is_notes" else marca
    origem_id = origem.execute(
        f"SELECT id FROM projects WHERE {coluna_origem} = 1 LIMIT 1"
    ).fetchone()
    destino_id = destino.execute(
        f"SELECT id FROM campaigns WHERE {marca} = 1 LIMIT 1"
    ).fetchone()
    if origem_id and destino_id:
        mapa_campanha[origem_id["id"]] = destino_id["id"]

campanhas = copia(
    "projects", "campaigns",
    {
        "id": "id", "name": "name", "description": "description", "position": "position",
        "archived": "archived", "created_at": "created_at", "updated_at": "updated_at",
        "color": "color", "is_journal": "is_notes", "show_catalogs": "show_catalogs",
        "is_mesa": "is_mesa",
    },
    where=(
        "WHERE (profile = 'dnd' OR is_mesa OR is_journal) "
        + (
            f"AND id NOT IN ({', '.join(literal_blob(i) for i in mapa_campanha)})"
            if mapa_campanha
            else ""
        )
        + " " + so_campanha
    ),
)

# Só entra conteúdo de campanha que existe no destino: o acervo de origem tem
# projetos de outros perfis (planejador) misturados na mesma tabela.
# O filtro roda na origem, então vale o id de origem: os das campanhas que já
# estão no destino mais os das linhas internas (Notas/Mesa) remapeadas.
ids_filtro = [linha["id"] for linha in destino.execute("SELECT id FROM campaigns")]
ids_filtro += [i for i in mapa_campanha if i not in ids_filtro]
ids_destino = ", ".join(literal_blob(i) for i in ids_filtro)
so_destino = f"WHERE project_id IN ({ids_destino})"

# --- conteúdo do acervo ----------------------------------------------------
copia(
    "sections", "sections",
    {"id": "id", "project_id": "campaign_id", "name": "name", "position": "position",
     "created_at": "created_at", "updated_at": "updated_at"},
    where=f"{so_destino} ORDER BY position",
)
copia(
    "tasks", "cards",
    {"id": "id", "project_id": "campaign_id", "campaign_id": "campaign_tag_id",
     "section_id": "section_id", "title": "title", "notes": "notes",
     "completed": "completed", "due_date": "due_date", "position": "position",
     "created_at": "created_at", "updated_at": "updated_at",
     "recurrence_freq": "recurrence_freq", "recurrence_interval": "recurrence_interval",
     "parent_id": "parent_card_id", "due_position": "due_position",
     "done_position": "done_position", "monster_count": "monster_count",
     "loot_gold": "loot_gold", "loot_count": "loot_count", "place_id": "place_id",
     "encounter_summary": "encounter_summary"},
    where=so_destino,
)
copia(
    "categories", "categories",
    {"id": "id", "project_id": "campaign_id", "name": "name", "color": "color",
     "position": "position", "created_at": "created_at", "updated_at": "updated_at"},
    where=so_destino,
)
# card_categories é vínculo puro (card_id, category_id), sem id próprio
linhas = origem.execute(
    "SELECT tc.task_id, tc.category_id FROM task_categories tc "
    "JOIN tasks t ON t.id = tc.task_id "
    "JOIN categories c ON c.id = tc.category_id "
    f"WHERE t.project_id IN ({ids_destino}) AND c.project_id IN ({ids_destino})"
).fetchall()
destino.executemany(
    "INSERT OR IGNORE INTO card_categories (card_id, category_id) VALUES (?, ?)",
    [(linha["task_id"], linha["category_id"]) for linha in linhas],
)
print(f"{'card_categories':<20} {len(linhas):>5} linhas")

copia(
    "checklist_items", "checklist_items",
    {"id": "id", "task_id": "card_id", "text": "text", "done": "done",
     "position": "position", "created_at": "created_at", "updated_at": "updated_at"},
)
copia(
    "comments", "comments",
    {"id": "id", "task_id": "card_id", "body": "body", "created_at": "created_at",
     "updated_at": "updated_at"},
)

# --- notas -----------------------------------------------------------------
copia(
    "journal_entries", "notes",
    {"id": "id", "entry_date": "entry_date", "position": "position", "content": "content",
     "created_at": "created_at", "updated_at": "updated_at", "title": "title",
     "project_id": "campaign_id", "kind": "kind", "archived": "archived",
     "bookmarks": "bookmarks"},
    where=so_destino,
)
copia(
    "journal_links", "note_links",
    {"id": "id", "entry_id": "note_id", "task_id": "card_id", "character_id": "character_id",
     "monster_id": "monster_id", "spell_id": "spell_id", "item_id": "item_id",
     "class_id": "class_id", "species_id": "species_id", "background_id": "background_id",
     "feat_id": "feat_id", "created_at": "created_at"},
)

# --- canvas ----------------------------------------------------------------
copia(
    "canvases", "canvases",
    {"id": "id", "name": "name", "project_id": "campaign_id", "position": "position",
     "locked": "locked", "created_at": "created_at", "updated_at": "updated_at"},
    where=f"WHERE project_id IN ({ids_destino}) OR project_id IS NULL",
)
copia(
    "canvas_nodes", "canvas_nodes",
    {"id": "id", "canvas_id": "canvas_id", "kind": "kind", "task_id": "card_id",
     "text": "text", "color": "color", "x": "x", "y": "y", "z": "z", "image_url": "image_url",
     "width": "width", "height": "height", "created_at": "created_at",
     "updated_at": "updated_at"},
)
copia(
    "canvas_edges", "canvas_edges",
    {"id": "id", "canvas_id": "canvas_id", "from_node_id": "from_node_id",
     "to_node_id": "to_node_id", "label": "label", "created_at": "created_at",
     "updated_at": "updated_at"},
)
copia(
    "canvas_strokes", "canvas_strokes",
    {"id": "id", "canvas_id": "canvas_id", "points": "points", "color": "color",
     "width": "width", "created_at": "created_at", "updated_at": "updated_at"},
)

# --- Mesa: fichas, NPCs, encontros e combate -------------------------------
copia(
    "characters", "characters",
    {"id": "id", "campaign_id": "campaign_tag_id", **{
        c: c for c in colunas(origem, "characters") if c not in ("id", "campaign_id")
    }},
)
copia(
    "character_entries", "character_entries",
    {"id": "id", **{c: c for c in colunas(origem, "character_entries") if c in colunas(destino, "character_entries") and c != "id"}},
)
copia(
    "npc_sheets", "npc_sheets",
    {"id": "id", **{c: c for c in colunas(origem, "npc_sheets") if c in colunas(destino, "npc_sheets") and c != "id"}},
)
copia(
    "npc_sheet_spells", "npc_sheet_spells",
    {"id": "id", **{c: c for c in colunas(origem, "npc_sheet_spells") if c in colunas(destino, "npc_sheet_spells") and c != "id"}},
)
copia(
    "encounter_monsters", "encounter_monsters",
    {"id": "id", "task_id": "card_id", **{
        c: c for c in colunas(origem, "encounter_monsters") if c not in ("id", "task_id")
    }},
)
copia(
    "loot_items", "loot_items",
    {"id": "id", "task_id": "card_id", **{
        c: c for c in colunas(origem, "loot_items") if c not in ("id", "task_id")
    }},
)
copia(
    "combats", "combats",
    {"id": "id", "encounter_id": "encounter_id", **{
        c: c for c in colunas(origem, "combats") if c not in ("id", "encounter_id")
    }},
)
copia(
    "combatants", "combatants",
    {"id": "id", **{c: c for c in colunas(origem, "combatants") if c in colunas(destino, "combatants") and c != "id"}},
)
copia(
    "monster_spells", "monster_spells",
    {"id": "id", **{c: c for c in colunas(origem, "monster_spells") if c in colunas(destino, "monster_spells") and c != "id"}},
)

# --- homebrew: monstro/magia que pertencem a uma campanha -------------------
for tabela in ("monsters", "spells"):
    copia(
        tabela, tabela,
        {"id": "id", "project_id": "campaign_tag_id", **{
            c: c for c in colunas(origem, tabela) if c not in ("id", "project_id")
        }},
        where="WHERE project_id IS NOT NULL",
    )

# --- tradução do catálogo (o seed traz o original; o trabalho é do usuário) --
if args.atualizar_catalogo:
    for tabela in ("monsters", "spells"):
        linhas = origem.execute(
            f"SELECT source, name, translation, translated_at, notes, color, portrait_url "
            f"FROM {tabela} WHERE translation IS NOT NULL AND translation NOT IN ('', '{{}}')"
        ).fetchall()
        atualizadas = 0
        for linha in linhas:
            cur = destino.execute(
                f"UPDATE {tabela} SET translation = ?, translated_at = ?, notes = ?, "
                f"color = ?, portrait_url = ? "
                f"WHERE source IS ? AND name = ? AND campaign_tag_id IS NULL",
                (linha["translation"], linha["translated_at"], linha["notes"],
                 linha["color"], linha["portrait_url"], linha["source"], linha["name"]),
            )
            atualizadas += cur.rowcount
        print(f"{tabela + ' (tradução)':<20} {atualizadas:>5} linhas")

destino.commit()

# --- conferência -----------------------------------------------------------
print()
for tabela in ("campaigns", "sections", "cards", "notes", "note_links", "canvases",
               "characters", "npc_sheets", "combats", "monsters", "spells"):
    total = destino.execute(f"SELECT COUNT(*) FROM {tabela}").fetchone()[0]
    print(f"{tabela:<20} {total:>6} no destino")
