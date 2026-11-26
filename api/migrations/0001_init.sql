-- Primeira migração do vertical do RPG.
--
-- O histórico anterior (tabelas `dnd_*`, `characters`, `monsters`, `spells`,
-- `combats`, ...) continua em `crates/server/migrations`, no núcleo: separar o
-- passado exigiria mexer nas FKs com `projects`/`tasks` e não traz ganho.
--
-- Daqui em diante, as migrações do RPG entram neste diretório e são aplicadas
-- por `kangen_rpg::migrate` no boot, registradas em `rpg._sqlx_migrations`
-- (o `search_path` é `rpg, public`). Tabelas novas sem qualificação nascem no
-- schema `rpg`; as existentes continuam em `public`.
CREATE TABLE IF NOT EXISTS rpg.meta (
    key text PRIMARY KEY,
    value text NOT NULL
);

INSERT INTO rpg.meta (key, value)
VALUES ('module', 'rpg')
ON CONFLICT (key) DO NOTHING;
