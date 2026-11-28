-- Schema do app em SQLite.
--
-- Uma campanha tem colunas (`sections`) e cards (`cards`): o card é o habitante
-- do acervo — NPC, encontro, local, região, item — e o que distingue um do
-- outro é a coluna onde ele mora mais as tabelas próprias (`npc_sheets`,
-- `encounter_monsters`, `characters`). Sessão e nota são `notes`, ligadas ao
-- resto por `note_links`. Aplicado pelo `sqlx::migrate` no boot e registrado em
-- `_sqlx_migrations`.
--
-- Diferenças em relação ao Postgres: uuid -> BLOB (é como o sqlx grava
-- `Uuid`), timestamptz -> TEXT, jsonb e text[] -> TEXT (JSON), boolean ->
-- INTEGER, sem schemas. Colunas `id` não têm default: o uuid é gerado em
-- Rust no insert.

CREATE TABLE canvas_edges (
    id BLOB NOT NULL,
    canvas_id BLOB NOT NULL,
    from_node_id BLOB NOT NULL,
    to_node_id BLOB NOT NULL,
    label TEXT DEFAULT '' NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    CONSTRAINT canvas_edges_distinct CHECK ((from_node_id <> to_node_id)),
    PRIMARY KEY (id),
    FOREIGN KEY (canvas_id) REFERENCES canvases(id) ON DELETE CASCADE,
    FOREIGN KEY (from_node_id) REFERENCES canvas_nodes(id) ON DELETE CASCADE,
    FOREIGN KEY (to_node_id) REFERENCES canvas_nodes(id) ON DELETE CASCADE
);

CREATE TABLE canvas_nodes (
    id BLOB NOT NULL,
    canvas_id BLOB NOT NULL,
    kind TEXT NOT NULL,
    card_id BLOB,
    text TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    x REAL DEFAULT 0 NOT NULL,
    y REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    image_url TEXT DEFAULT '' NOT NULL,
    width REAL DEFAULT 0 NOT NULL,
    height REAL DEFAULT 0 NOT NULL,
    z REAL DEFAULT 0 NOT NULL,
    CONSTRAINT canvas_nodes_image_size CHECK (((kind <> 'image') OR ((width > (0)) AND (height > (0))))),
    CONSTRAINT canvas_nodes_image_url CHECK (((kind <> 'image') OR (image_url <> ''))),
    CONSTRAINT canvas_nodes_kind CHECK ((((kind = 'card') AND (card_id IS NOT NULL)) OR ((kind IN ('note','image')) AND (card_id IS NULL)))),
    PRIMARY KEY (id),
    FOREIGN KEY (canvas_id) REFERENCES canvases(id) ON DELETE CASCADE,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE canvas_strokes (
    id BLOB NOT NULL,
    canvas_id BLOB NOT NULL,
    points REAL[] NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    width REAL DEFAULT 2 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (canvas_id) REFERENCES canvases(id) ON DELETE CASCADE
);

CREATE TABLE canvases (
    id BLOB NOT NULL,
    name TEXT NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    campaign_id BLOB,
    locked INTEGER DEFAULT 0 NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE categories (
    id BLOB NOT NULL,
    campaign_id BLOB NOT NULL,
    name TEXT NOT NULL,
    color TEXT DEFAULT '#4f8cff' NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE character_entries (
    id BLOB NOT NULL,
    character_id BLOB NOT NULL,
    kind TEXT NOT NULL,
    name TEXT DEFAULT '' NOT NULL,
    level INTEGER,
    casting_time TEXT,
    range TEXT,
    concentration INTEGER DEFAULT 0 NOT NULL,
    ritual INTEGER DEFAULT 0 NOT NULL,
    material INTEGER DEFAULT 0 NOT NULL,
    atk_bonus TEXT,
    damage TEXT,
    quantity INTEGER,
    notes TEXT DEFAULT '' NOT NULL,
    "position" INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    spell_id BLOB,
    item_id BLOB,
    feat_id BLOB,
    species_id BLOB,
    origin TEXT DEFAULT 'manual' NOT NULL,
    origin_key TEXT,
    CONSTRAINT character_entries_kind_check CHECK ((kind IN ('feature','trait','feat','weapon','spell','equipment','attunement'))),
    CONSTRAINT character_entries_origin_check CHECK ((origin IN ('manual','class','subclass','species','background'))),
    PRIMARY KEY (id),
    FOREIGN KEY (character_id) REFERENCES characters(id) ON DELETE CASCADE,
    FOREIGN KEY (feat_id) REFERENCES dnd_feats(id) ON DELETE SET NULL,
    FOREIGN KEY (item_id) REFERENCES dnd_items(id) ON DELETE SET NULL,
    FOREIGN KEY (species_id) REFERENCES dnd_species(id) ON DELETE SET NULL,
    FOREIGN KEY (spell_id) REFERENCES spells(id) ON DELETE SET NULL
);

CREATE TABLE characters (
    id BLOB NOT NULL,
    campaign_tag_id BLOB,
    name TEXT NOT NULL,
    class TEXT DEFAULT '' NOT NULL,
    level INTEGER DEFAULT 1 NOT NULL,
    subclass TEXT DEFAULT '' NOT NULL,
    species TEXT DEFAULT '' NOT NULL,
    background TEXT DEFAULT '' NOT NULL,
    xp INTEGER DEFAULT 0 NOT NULL,
    size TEXT DEFAULT '' NOT NULL,
    speed TEXT DEFAULT '' NOT NULL,
    ac INTEGER DEFAULT 10 NOT NULL,
    shield_bonus INTEGER DEFAULT 0 NOT NULL,
    hp_current INTEGER DEFAULT 0 NOT NULL,
    hp_max INTEGER DEFAULT 0 NOT NULL,
    hp_temp INTEGER DEFAULT 0 NOT NULL,
    hit_dice_spent INTEGER DEFAULT 0 NOT NULL,
    hit_dice_max INTEGER DEFAULT 0 NOT NULL,
    death_saves_successes INTEGER DEFAULT 0 NOT NULL,
    death_saves_failures INTEGER DEFAULT 0 NOT NULL,
    heroic_inspiration INTEGER DEFAULT 0 NOT NULL,
    proficiency_bonus INTEGER,
    initiative_bonus INTEGER DEFAULT 0 NOT NULL,
    strength INTEGER DEFAULT 10 NOT NULL,
    dexterity INTEGER DEFAULT 10 NOT NULL,
    constitution INTEGER DEFAULT 10 NOT NULL,
    intelligence INTEGER DEFAULT 10 NOT NULL,
    wisdom INTEGER DEFAULT 10 NOT NULL,
    charisma INTEGER DEFAULT 10 NOT NULL,
    saving_throws TEXT DEFAULT '{}' NOT NULL,
    skills TEXT DEFAULT '{}' NOT NULL,
    armor_training TEXT DEFAULT '{}' NOT NULL,
    weapon_profs TEXT DEFAULT '' NOT NULL,
    tool_profs TEXT DEFAULT '' NOT NULL,
    languages TEXT DEFAULT '' NOT NULL,
    appearance TEXT DEFAULT '' NOT NULL,
    backstory TEXT DEFAULT '' NOT NULL,
    alignment TEXT DEFAULT '' NOT NULL,
    equipment TEXT DEFAULT '' NOT NULL,
    coins TEXT DEFAULT '{}' NOT NULL,
    spellcasting_ability TEXT DEFAULT '' NOT NULL,
    spell_slots TEXT DEFAULT '{}' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    portrait_url TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    ability_increase TEXT DEFAULT '{}' NOT NULL,
    class_id BLOB,
    subclass_key TEXT DEFAULT '' NOT NULL,
    species_id BLOB,
    background_id BLOB,
    autofill TEXT DEFAULT '{}' NOT NULL,
    resources TEXT DEFAULT '{}' NOT NULL,
    resistances TEXT DEFAULT '' NOT NULL,
    CONSTRAINT characters_death_saves_failures_check CHECK (((death_saves_failures >= 0) AND (death_saves_failures <= 3))),
    CONSTRAINT characters_death_saves_successes_check CHECK (((death_saves_successes >= 0) AND (death_saves_successes <= 3))),
    CONSTRAINT characters_level_check CHECK (((level >= 1) AND (level <= 20))),
    PRIMARY KEY (id),
    FOREIGN KEY (background_id) REFERENCES dnd_backgrounds(id) ON DELETE SET NULL,
    FOREIGN KEY (campaign_tag_id) REFERENCES campaigns(id) ON DELETE SET NULL,
    FOREIGN KEY (class_id) REFERENCES dnd_classes(id) ON DELETE SET NULL,
    FOREIGN KEY (species_id) REFERENCES dnd_species(id) ON DELETE SET NULL
);

CREATE TABLE checklist_items (
    id BLOB NOT NULL,
    card_id BLOB NOT NULL,
    content TEXT NOT NULL,
    done INTEGER DEFAULT 0 NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE combatants (
    id BLOB NOT NULL,
    combat_id BLOB NOT NULL,
    character_id BLOB,
    monster_id BLOB,
    kind TEXT DEFAULT 'npc' NOT NULL,
    name TEXT NOT NULL,
    initiative INTEGER DEFAULT 0 NOT NULL,
    initiative_bonus INTEGER DEFAULT 0 NOT NULL,
    hp_current INTEGER DEFAULT 0 NOT NULL,
    hp_max INTEGER DEFAULT 0 NOT NULL,
    hp_temp INTEGER DEFAULT 0 NOT NULL,
    ac INTEGER DEFAULT 10 NOT NULL,
    conditions TEXT DEFAULT '[]' NOT NULL,
    concentrating TEXT DEFAULT '' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    defeated INTEGER DEFAULT 0 NOT NULL,
    xp INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    summon_level INTEGER DEFAULT 0 NOT NULL,
    CONSTRAINT combatants_hp_temp_check CHECK ((hp_temp >= 0)),
    CONSTRAINT combatants_kind_check CHECK ((kind IN ('pc','monster','npc'))),
    CONSTRAINT combatants_summon_level_check CHECK (((summon_level >= 0) AND (summon_level <= 9))),
    PRIMARY KEY (id),
    FOREIGN KEY (character_id) REFERENCES characters(id) ON DELETE CASCADE,
    FOREIGN KEY (combat_id) REFERENCES combats(id) ON DELETE CASCADE,
    FOREIGN KEY (monster_id) REFERENCES monsters(id) ON DELETE SET NULL
);

CREATE TABLE combats (
    id BLOB NOT NULL,
    session_id BLOB,
    encounter_id BLOB,
    name TEXT DEFAULT '' NOT NULL,
    round INTEGER DEFAULT 1 NOT NULL,
    turn_combatant_id BLOB,
    status TEXT DEFAULT 'active' NOT NULL,
    started_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    finished_at TEXT,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    CONSTRAINT combats_round_check CHECK ((round >= 1)),
    CONSTRAINT combats_status_check CHECK ((status IN ('active','finished'))),
    PRIMARY KEY (id),
    FOREIGN KEY (encounter_id) REFERENCES cards(id) ON DELETE SET NULL,
    FOREIGN KEY (session_id) REFERENCES notes(id) ON DELETE SET NULL
);

CREATE TABLE comments (
    id BLOB NOT NULL,
    card_id BLOB NOT NULL,
    body TEXT NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE dnd_backgrounds (
    id BLOB NOT NULL,
    source TEXT DEFAULT 'XPHB' NOT NULL,
    name TEXT NOT NULL,
    source_page INTEGER,
    abilities TEXT DEFAULT '[]' NOT NULL,
    ability_options TEXT DEFAULT '[]' NOT NULL,
    feat TEXT DEFAULT '' NOT NULL,
    skills TEXT DEFAULT '[]' NOT NULL,
    tools TEXT DEFAULT '[]' NOT NULL,
    equipment TEXT DEFAULT '' NOT NULL,
    description TEXT DEFAULT '' NOT NULL,
    body TEXT DEFAULT '' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    PRIMARY KEY (id)
);

CREATE TABLE dnd_classes (
    id BLOB NOT NULL,
    source TEXT DEFAULT 'XPHB' NOT NULL,
    name TEXT NOT NULL,
    source_page INTEGER,
    hit_die INTEGER DEFAULT 8 NOT NULL,
    primary_abilities TEXT DEFAULT '[]' NOT NULL,
    saving_throws TEXT DEFAULT '[]' NOT NULL,
    armor_training TEXT DEFAULT '[]' NOT NULL,
    weapon_proficiencies TEXT DEFAULT '[]' NOT NULL,
    tool_proficiencies TEXT DEFAULT '[]' NOT NULL,
    skill_count INTEGER DEFAULT 0 NOT NULL,
    skill_options TEXT DEFAULT '[]' NOT NULL,
    starting_equipment TEXT DEFAULT '' NOT NULL,
    spellcasting TEXT DEFAULT '{}' NOT NULL,
    subclass_title TEXT DEFAULT '' NOT NULL,
    subclass_levels TEXT DEFAULT '{}' NOT NULL,
    description TEXT DEFAULT '' NOT NULL,
    level_table TEXT DEFAULT '{"groups": []}' NOT NULL,
    features TEXT DEFAULT '[]' NOT NULL,
    subclasses TEXT DEFAULT '[]' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    CONSTRAINT dnd_classes_hit_die_check CHECK (((hit_die >= 4) AND (hit_die <= 12))),
    CONSTRAINT dnd_classes_skill_count_check CHECK ((skill_count >= 0)),
    PRIMARY KEY (id)
);

CREATE TABLE dnd_feats (
    id BLOB NOT NULL,
    source TEXT DEFAULT 'XPHB' NOT NULL,
    name TEXT NOT NULL,
    source_page INTEGER,
    category TEXT DEFAULT '' NOT NULL,
    prerequisite TEXT DEFAULT '' NOT NULL,
    repeatable INTEGER DEFAULT 0 NOT NULL,
    body TEXT DEFAULT '' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    CONSTRAINT dnd_feats_category_check CHECK ((category IN ('','O','G','FS','EB'))),
    PRIMARY KEY (id)
);

CREATE TABLE dnd_items (
    id BLOB NOT NULL,
    source TEXT DEFAULT 'XPHB' NOT NULL,
    name TEXT NOT NULL,
    source_page INTEGER,
    kind TEXT DEFAULT 'gear' NOT NULL,
    type_code TEXT DEFAULT '' NOT NULL,
    item_type TEXT DEFAULT '' NOT NULL,
    rarity TEXT DEFAULT '' NOT NULL,
    attunement TEXT DEFAULT '' NOT NULL,
    weight REAL,
    value_cp INTEGER,
    damage TEXT DEFAULT '' NOT NULL,
    range TEXT DEFAULT '' NOT NULL,
    properties TEXT DEFAULT '[]' NOT NULL,
    mastery TEXT DEFAULT '[]' NOT NULL,
    armor_class TEXT DEFAULT '' NOT NULL,
    strength_req INTEGER,
    stealth_disadvantage INTEGER DEFAULT 0 NOT NULL,
    body TEXT DEFAULT '' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    CONSTRAINT dnd_items_kind_check CHECK ((kind IN ('gear','magic'))),
    PRIMARY KEY (id)
);

CREATE TABLE dnd_species (
    id BLOB NOT NULL,
    source TEXT DEFAULT 'XPHB' NOT NULL,
    name TEXT NOT NULL,
    source_page INTEGER,
    creature_types TEXT DEFAULT '[]' NOT NULL,
    size TEXT DEFAULT '' NOT NULL,
    speed INTEGER DEFAULT 30 NOT NULL,
    darkvision INTEGER DEFAULT 0 NOT NULL,
    resist TEXT DEFAULT '[]' NOT NULL,
    resist_choices TEXT DEFAULT '[]' NOT NULL,
    skill_count INTEGER DEFAULT 0 NOT NULL,
    skill_options TEXT DEFAULT '[]' NOT NULL,
    description TEXT DEFAULT '' NOT NULL,
    traits TEXT DEFAULT '[]' NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    CONSTRAINT dnd_species_darkvision_check CHECK ((darkvision >= 0)),
    CONSTRAINT dnd_species_skill_count_check CHECK ((skill_count >= 0)),
    CONSTRAINT dnd_species_speed_check CHECK ((speed >= 0)),
    PRIMARY KEY (id)
);

CREATE TABLE encounter_monsters (
    id BLOB NOT NULL,
    card_id BLOB NOT NULL,
    monster_id BLOB NOT NULL,
    quantity INTEGER DEFAULT 1 NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    CONSTRAINT encounter_monsters_quantity_check CHECK ((quantity > 0)),
    PRIMARY KEY (id),
    UNIQUE (card_id, monster_id),
    FOREIGN KEY (monster_id) REFERENCES monsters(id) ON DELETE CASCADE,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE notes (
    id BLOB NOT NULL,
    entry_date TEXT,
    "position" REAL DEFAULT 0 NOT NULL,
    content TEXT DEFAULT '' NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    title TEXT DEFAULT '' NOT NULL,
    campaign_id BLOB,
    kind TEXT DEFAULT 'session' NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    bookmarks TEXT DEFAULT '[]' NOT NULL,
    CONSTRAINT notes_kind_check CHECK ((kind IN ('session','note'))),
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE note_links (
    id BLOB NOT NULL,
    note_id BLOB NOT NULL,
    card_id BLOB,
    character_id BLOB,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    monster_id BLOB,
    spell_id BLOB,
    item_id BLOB,
    class_id BLOB,
    species_id BLOB,
    background_id BLOB,
    feat_id BLOB,
    CONSTRAINT note_links_one_target CHECK ((((((((((((card_id IS NOT NULL)) + ((character_id IS NOT NULL))) + ((monster_id IS NOT NULL))) + ((spell_id IS NOT NULL))) + ((item_id IS NOT NULL))) + ((class_id IS NOT NULL))) + ((species_id IS NOT NULL))) + ((background_id IS NOT NULL))) + ((feat_id IS NOT NULL))) = 1)),
    PRIMARY KEY (id),
    FOREIGN KEY (background_id) REFERENCES dnd_backgrounds(id) ON DELETE CASCADE,
    FOREIGN KEY (character_id) REFERENCES characters(id) ON DELETE CASCADE,
    FOREIGN KEY (class_id) REFERENCES dnd_classes(id) ON DELETE CASCADE,
    FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE,
    FOREIGN KEY (feat_id) REFERENCES dnd_feats(id) ON DELETE CASCADE,
    FOREIGN KEY (item_id) REFERENCES dnd_items(id) ON DELETE CASCADE,
    FOREIGN KEY (monster_id) REFERENCES monsters(id) ON DELETE CASCADE,
    FOREIGN KEY (species_id) REFERENCES dnd_species(id) ON DELETE CASCADE,
    FOREIGN KEY (spell_id) REFERENCES spells(id) ON DELETE CASCADE,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE loot_items (
    id BLOB NOT NULL,
    card_id BLOB NOT NULL,
    item_id BLOB NOT NULL,
    quantity INTEGER DEFAULT 1 NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    CONSTRAINT loot_items_quantity_check CHECK ((quantity > 0)),
    PRIMARY KEY (id),
    UNIQUE (card_id, item_id),
    FOREIGN KEY (item_id) REFERENCES dnd_items(id) ON DELETE CASCADE,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE monster_spells (
    id BLOB NOT NULL,
    monster_id BLOB NOT NULL,
    spell_id BLOB NOT NULL,
    usage TEXT DEFAULT '' NOT NULL,
    slots INTEGER,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    CONSTRAINT monster_spells_slots_check CHECK (((slots IS NULL) OR (slots >= 0))),
    PRIMARY KEY (id),
    UNIQUE (monster_id, spell_id, usage),
    FOREIGN KEY (monster_id) REFERENCES monsters(id) ON DELETE CASCADE,
    FOREIGN KEY (spell_id) REFERENCES spells(id) ON DELETE CASCADE
);

CREATE TABLE monsters (
    id BLOB NOT NULL,
    campaign_tag_id BLOB,
    name TEXT NOT NULL,
    size TEXT DEFAULT '' NOT NULL,
    kind TEXT DEFAULT '' NOT NULL,
    type_tags TEXT DEFAULT '[]' NOT NULL,
    alignment TEXT DEFAULT '[]' NOT NULL,
    family TEXT DEFAULT '' NOT NULL,
    source TEXT DEFAULT '' NOT NULL,
    source_page INTEGER,
    cr TEXT DEFAULT '' NOT NULL,
    cr_value REAL DEFAULT 0 NOT NULL,
    xp INTEGER DEFAULT 0 NOT NULL,
    xp_lair INTEGER,
    proficiency_bonus INTEGER DEFAULT 2 NOT NULL,
    ac INTEGER DEFAULT 10 NOT NULL,
    hp_average INTEGER DEFAULT 0 NOT NULL,
    hp_formula TEXT DEFAULT '' NOT NULL,
    initiative_bonus INTEGER DEFAULT 0 NOT NULL,
    speed TEXT DEFAULT '{}' NOT NULL,
    strength INTEGER DEFAULT 10 NOT NULL,
    dexterity INTEGER DEFAULT 10 NOT NULL,
    constitution INTEGER DEFAULT 10 NOT NULL,
    intelligence INTEGER DEFAULT 10 NOT NULL,
    wisdom INTEGER DEFAULT 10 NOT NULL,
    charisma INTEGER DEFAULT 10 NOT NULL,
    saves TEXT DEFAULT '{}' NOT NULL,
    skills TEXT DEFAULT '{}' NOT NULL,
    passive_perception INTEGER DEFAULT 10 NOT NULL,
    resistances TEXT DEFAULT '[]' NOT NULL,
    immunities TEXT DEFAULT '[]' NOT NULL,
    vulnerabilities TEXT DEFAULT '[]' NOT NULL,
    condition_immunities TEXT DEFAULT '[]' NOT NULL,
    senses TEXT DEFAULT '[]' NOT NULL,
    languages TEXT DEFAULT '[]' NOT NULL,
    gear TEXT DEFAULT '[]' NOT NULL,
    environment TEXT DEFAULT '[]' NOT NULL,
    treasure TEXT DEFAULT '[]' NOT NULL,
    traits TEXT DEFAULT '[]' NOT NULL,
    actions TEXT DEFAULT '[]' NOT NULL,
    bonus_actions TEXT DEFAULT '[]' NOT NULL,
    reactions TEXT DEFAULT '[]' NOT NULL,
    legendary_actions TEXT DEFAULT '[]' NOT NULL,
    legendary_uses INTEGER DEFAULT 0 NOT NULL,
    legendary_uses_lair INTEGER DEFAULT 0 NOT NULL,
    lair_actions TEXT DEFAULT '' NOT NULL,
    regional_effects TEXT DEFAULT '' NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    notes TEXT DEFAULT '' NOT NULL,
    portrait_url TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    ac_note TEXT DEFAULT '' NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_tag_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE npc_sheet_spells (
    id BLOB NOT NULL,
    npc_sheet_id BLOB NOT NULL,
    spell_id BLOB NOT NULL,
    usage TEXT DEFAULT 'Prepared' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    UNIQUE (npc_sheet_id, spell_id, usage),
    FOREIGN KEY (npc_sheet_id) REFERENCES npc_sheets(id) ON DELETE CASCADE,
    FOREIGN KEY (spell_id) REFERENCES spells(id) ON DELETE CASCADE
);

CREATE TABLE npc_sheets (
    id BLOB NOT NULL,
    card_id BLOB NOT NULL,
    alias TEXT DEFAULT '' NOT NULL,
    portrait_url TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    occupation TEXT DEFAULT '' NOT NULL,
    attitude TEXT DEFAULT 'unknown' NOT NULL,
    status TEXT DEFAULT 'alive' NOT NULL,
    summary TEXT DEFAULT '' NOT NULL,
    appearance TEXT DEFAULT '' NOT NULL,
    personality TEXT DEFAULT '' NOT NULL,
    motivation TEXT DEFAULT '' NOT NULL,
    history TEXT DEFAULT '' NOT NULL,
    hooks TEXT DEFAULT '' NOT NULL,
    monster_id BLOB,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    species_id BLOB,
    class_id BLOB,
    class_level INTEGER,
    place_id BLOB,
    faction_id BLOB,
    CONSTRAINT npc_sheets_attitude_check CHECK ((attitude IN ('ally','friendly','neutral','hostile','unknown'))),
    CONSTRAINT npc_sheets_class_level_check CHECK (((class_level IS NULL) OR ((class_level >= 1) AND (class_level <= 20)))),
    CONSTRAINT npc_sheets_status_check CHECK ((status IN ('alive','dead','missing'))),
    PRIMARY KEY (id),
    UNIQUE (card_id),
    FOREIGN KEY (class_id) REFERENCES dnd_classes(id) ON DELETE SET NULL,
    FOREIGN KEY (faction_id) REFERENCES cards(id) ON DELETE SET NULL,
    FOREIGN KEY (monster_id) REFERENCES monsters(id) ON DELETE SET NULL,
    FOREIGN KEY (place_id) REFERENCES cards(id) ON DELETE SET NULL,
    FOREIGN KEY (species_id) REFERENCES dnd_species(id) ON DELETE SET NULL,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE campaigns (
    id BLOB NOT NULL,
    name TEXT NOT NULL,
    description TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    color TEXT DEFAULT '#4f8cff' NOT NULL,
    is_notes INTEGER DEFAULT 0 NOT NULL,
    show_catalogs INTEGER DEFAULT 1 NOT NULL,
    is_mesa INTEGER DEFAULT 0 NOT NULL,
    PRIMARY KEY (id)
);

CREATE TABLE sections (
    id BLOB NOT NULL,
    campaign_id BLOB NOT NULL,
    name TEXT NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE spells (
    id BLOB NOT NULL,
    campaign_tag_id BLOB,
    name TEXT NOT NULL,
    source TEXT DEFAULT '' NOT NULL,
    source_page INTEGER,
    level INTEGER DEFAULT 0 NOT NULL,
    school TEXT DEFAULT '' NOT NULL,
    casting_time TEXT DEFAULT '' NOT NULL,
    range TEXT DEFAULT '' NOT NULL,
    components TEXT DEFAULT '' NOT NULL,
    material TEXT DEFAULT '' NOT NULL,
    duration TEXT DEFAULT '' NOT NULL,
    concentration INTEGER DEFAULT 0 NOT NULL,
    ritual INTEGER DEFAULT 0 NOT NULL,
    attack TEXT DEFAULT '[]' NOT NULL,
    saving_throw TEXT DEFAULT '[]' NOT NULL,
    damage_types TEXT DEFAULT '[]' NOT NULL,
    conditions TEXT DEFAULT '[]' NOT NULL,
    classes TEXT DEFAULT '[]' NOT NULL,
    body TEXT DEFAULT '' NOT NULL,
    higher_level TEXT DEFAULT '' NOT NULL,
    translation TEXT DEFAULT '{}' NOT NULL,
    translated_at TEXT,
    notes TEXT DEFAULT '' NOT NULL,
    color TEXT DEFAULT '' NOT NULL,
    "position" REAL DEFAULT 0 NOT NULL,
    archived INTEGER DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    subclasses TEXT DEFAULT '[]' NOT NULL,
    CONSTRAINT spells_level_check CHECK (((level >= 0) AND (level <= 9))),
    CONSTRAINT spells_school_check CHECK ((school IN ('','A','C','D','E','I','N','T','V'))),
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_tag_id) REFERENCES campaigns(id) ON DELETE CASCADE
);

CREATE TABLE card_categories (
    card_id BLOB NOT NULL,
    category_id BLOB NOT NULL,
    PRIMARY KEY (card_id, category_id),
    FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE,
    FOREIGN KEY (card_id) REFERENCES cards(id) ON DELETE CASCADE
);

CREATE TABLE cards (
    id BLOB NOT NULL,
    campaign_id BLOB NOT NULL,
    section_id BLOB,
    title TEXT NOT NULL,
    notes TEXT DEFAULT '' NOT NULL,
    completed INTEGER DEFAULT 0 NOT NULL,
    due_date TEXT,
    "position" REAL DEFAULT 0 NOT NULL,
    created_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    updated_at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%f+00:00','now')) NOT NULL,
    recurrence_freq TEXT,
    recurrence_interval INTEGER DEFAULT 1 NOT NULL,
    parent_card_id BLOB,
    due_position REAL DEFAULT 0 NOT NULL,
    done_position REAL DEFAULT 0 NOT NULL,
    monster_count INTEGER DEFAULT 0 NOT NULL,
    loot_gold INTEGER DEFAULT 0 NOT NULL,
    loot_count INTEGER DEFAULT 0 NOT NULL,
    place_id BLOB,
    encounter_summary TEXT DEFAULT '' NOT NULL,
    -- Etiqueta: a campanha a que o card se refere (o encontro guardado no
    -- acervo da Mesa pertence a uma campanha). `campaign_id` acima é o board
    -- onde o card mora.
    campaign_tag_id BLOB,
    CONSTRAINT cards_loot_count_check CHECK ((loot_count >= 0)),
    CONSTRAINT cards_loot_gold_check CHECK ((loot_gold >= 0)),
    CONSTRAINT cards_monster_count_check CHECK ((monster_count >= 0)),
    CONSTRAINT cards_recurrence_freq_check CHECK (((recurrence_freq IS NULL) OR (recurrence_freq IN ('daily','weekly','monthly','yearly')))),
    CONSTRAINT cards_recurrence_interval_check CHECK ((recurrence_interval >= 1)),
    PRIMARY KEY (id),
    FOREIGN KEY (campaign_tag_id) REFERENCES campaigns(id) ON DELETE SET NULL,
    FOREIGN KEY (parent_card_id) REFERENCES cards(id) ON DELETE CASCADE,
    FOREIGN KEY (place_id) REFERENCES cards(id) ON DELETE SET NULL,
    FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE,
    FOREIGN KEY (section_id) REFERENCES sections(id) ON DELETE SET NULL
);

CREATE TABLE meta (
    key TEXT NOT NULL,
    value TEXT NOT NULL,
    PRIMARY KEY (key)
);

CREATE INDEX canvas_edges_canvas_id_idx ON canvas_edges (canvas_id);
CREATE UNIQUE INDEX canvas_edges_canvas_id_from_node_id_key ON canvas_edges (canvas_id, from_node_id, to_node_id);
CREATE INDEX canvas_nodes_canvas_id_idx ON canvas_nodes (canvas_id);
CREATE INDEX canvas_nodes_canvas_id_z_idx ON canvas_nodes (canvas_id, z);
CREATE INDEX canvas_strokes_canvas_id_idx ON canvas_strokes (canvas_id);
CREATE INDEX canvases_campaign_id_position_idx ON canvases (campaign_id, "position");
CREATE INDEX categories_campaign_id_idx ON categories (campaign_id);
CREATE UNIQUE INDEX categories_campaign_id_lower_key ON categories (campaign_id, lower(name));
CREATE INDEX character_entries_character_id_kind_idx ON character_entries (character_id, kind, "position");
CREATE INDEX character_entries_feat_id_idx ON character_entries (feat_id) WHERE (feat_id IS NOT NULL);
CREATE INDEX character_entries_item_id_idx ON character_entries (item_id) WHERE (item_id IS NOT NULL);
CREATE UNIQUE INDEX character_entries_character_id_origin_key_origin_key_key ON character_entries (character_id, origin_key) WHERE (origin_key IS NOT NULL);
CREATE INDEX character_entries_species_id_idx ON character_entries (species_id) WHERE (species_id IS NOT NULL);
CREATE INDEX character_entries_spell_id_idx ON character_entries (spell_id) WHERE (spell_id IS NOT NULL);
CREATE INDEX characters_background_id_idx ON characters (background_id) WHERE (background_id IS NOT NULL);
CREATE INDEX characters_campaign_tag_id_archived_idx ON characters (campaign_tag_id, archived, "position");
CREATE INDEX characters_class_id_idx ON characters (class_id) WHERE (class_id IS NOT NULL);
CREATE INDEX characters_species_id_idx ON characters (species_id) WHERE (species_id IS NOT NULL);
CREATE INDEX checklist_items_card_id_position_idx ON checklist_items (card_id, "position");
CREATE INDEX combatants_character_id_idx ON combatants (character_id);
CREATE INDEX combatants_combat_id_position_idx ON combatants (combat_id, "position");
CREATE UNIQUE INDEX combats_status_key ON combats (status) WHERE (status = 'active');
CREATE INDEX comments_card_id_created_at_idx ON comments (card_id, created_at);
CREATE INDEX dnd_backgrounds_lower_name_idx ON dnd_backgrounds (lower(name));
CREATE UNIQUE INDEX dnd_backgrounds_source_name_key ON dnd_backgrounds (source, name);
CREATE INDEX dnd_classes_lower_name_idx ON dnd_classes (lower(name));
CREATE UNIQUE INDEX dnd_classes_source_name_key ON dnd_classes (source, name);
CREATE INDEX dnd_feats_category_idx ON dnd_feats (category);
CREATE INDEX dnd_feats_lower_name_idx ON dnd_feats (lower(name));
CREATE UNIQUE INDEX dnd_feats_source_name_key ON dnd_feats (source, name);
CREATE INDEX dnd_items_kind_idx ON dnd_items (kind);
CREATE INDEX dnd_items_lower_name_idx ON dnd_items (lower(name));
CREATE UNIQUE INDEX dnd_items_lower_name_key ON dnd_items (lower(name));
CREATE INDEX dnd_items_rarity_idx ON dnd_items (rarity);
CREATE UNIQUE INDEX dnd_items_source_name_key ON dnd_items (source, name);
CREATE INDEX dnd_items_item_type_idx ON dnd_items (item_type);
CREATE INDEX dnd_species_lower_name_idx ON dnd_species (lower(name));
CREATE UNIQUE INDEX dnd_species_source_name_key ON dnd_species (source, name);
CREATE INDEX encounter_monsters_card_id_position_idx ON encounter_monsters (card_id, "position");
CREATE INDEX notes_entry_date_position_idx ON notes (entry_date, "position");
CREATE INDEX notes_campaign_id_kind_idx ON notes (campaign_id, kind);
CREATE INDEX notes_campaign_id_position_idx ON notes (campaign_id, "position", created_at);
CREATE UNIQUE INDEX note_links_note_id_background_id_background_id_key ON note_links (note_id, background_id) WHERE (background_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_character_id_character_id_key ON note_links (note_id, character_id) WHERE (character_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_class_id_class_id_key ON note_links (note_id, class_id) WHERE (class_id IS NOT NULL);
CREATE INDEX note_links_note_id_created_at_idx ON note_links (note_id, created_at);
CREATE UNIQUE INDEX note_links_note_id_feat_id_feat_id_key ON note_links (note_id, feat_id) WHERE (feat_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_item_id_item_id_key ON note_links (note_id, item_id) WHERE (item_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_monster_id_monster_id_key ON note_links (note_id, monster_id) WHERE (monster_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_species_id_species_id_key ON note_links (note_id, species_id) WHERE (species_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_spell_id_spell_id_key ON note_links (note_id, spell_id) WHERE (spell_id IS NOT NULL);
CREATE UNIQUE INDEX note_links_note_id_card_id_card_id_key ON note_links (note_id, card_id) WHERE (card_id IS NOT NULL);
CREATE INDEX loot_items_item_id_idx ON loot_items (item_id);
CREATE INDEX loot_items_card_id_position_idx ON loot_items (card_id, "position");
CREATE INDEX monster_spells_monster_id_position_idx ON monster_spells (monster_id, "position");
CREATE INDEX monster_spells_spell_id_idx ON monster_spells (spell_id);
CREATE INDEX monsters_cr_value_idx ON monsters (cr_value);
CREATE UNIQUE INDEX monsters_source_name_key ON monsters (source, name) WHERE (campaign_tag_id IS NULL);
CREATE INDEX monsters_kind_idx ON monsters (kind);
CREATE INDEX monsters_lower_name_idx ON monsters (lower(name));
CREATE INDEX monsters_campaign_tag_id_archived_idx ON monsters (campaign_tag_id, archived, "position");
CREATE INDEX npc_sheet_spells_npc_sheet_id_position_idx ON npc_sheet_spells (npc_sheet_id, "position");
CREATE INDEX npc_sheet_spells_spell_id_idx ON npc_sheet_spells (spell_id);
CREATE INDEX npc_sheets_class_id_idx ON npc_sheets (class_id);
CREATE INDEX npc_sheets_faction_id_idx ON npc_sheets (faction_id);
CREATE INDEX npc_sheets_place_id_idx ON npc_sheets (place_id);
CREATE INDEX npc_sheets_species_id_idx ON npc_sheets (species_id);
CREATE INDEX npc_sheets_card_id_idx ON npc_sheets (card_id);
CREATE UNIQUE INDEX campaigns_is_notes_key ON campaigns (is_notes) WHERE is_notes;
CREATE UNIQUE INDEX campaigns_is_mesa_key ON campaigns (is_mesa) WHERE is_mesa;
CREATE INDEX sections_campaign_id_position_idx ON sections (campaign_id, "position");
CREATE UNIQUE INDEX spells_source_name_key ON spells (source, name) WHERE (campaign_tag_id IS NULL);
CREATE UNIQUE INDEX spells_lower_name_key ON spells (lower(name)) WHERE (campaign_tag_id IS NULL);
CREATE INDEX spells_level_idx ON spells (level);
CREATE INDEX spells_lower_name_idx ON spells (lower(name));
CREATE INDEX spells_campaign_tag_id_archived_idx ON spells (campaign_tag_id, archived, "position");
CREATE INDEX spells_school_idx ON spells (school);
CREATE INDEX card_categories_category_id_idx ON card_categories (category_id);
CREATE INDEX cards_campaign_id_idx ON cards (campaign_id);
CREATE INDEX cards_campaign_id_done_position_idx ON cards (campaign_id, done_position) WHERE completed;
CREATE INDEX cards_due_date_due_position_idx ON cards (due_date, due_position);
CREATE INDEX cards_parent_card_id_idx ON cards (parent_card_id);
CREATE INDEX cards_place_id_idx ON cards (place_id);
CREATE INDEX cards_campaign_id_idx_2 ON cards (campaign_id);
CREATE INDEX cards_recurrence_freq_idx ON cards (recurrence_freq) WHERE (recurrence_freq IS NOT NULL);
CREATE INDEX cards_section_id_position_idx ON cards (section_id, "position");
