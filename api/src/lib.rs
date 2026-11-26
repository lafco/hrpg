//! Vertical do RPG (perfil `dnd`): rotas, regras e tradução do bestiário.
//!
//! O crate não sobe servidor próprio. O `kangen-server` monta este roteador
//! dentro de `/api/v1` (`merge(kangen_rpg::router())`), herdando o guard de
//! token e o estado da aplicação.
//!
//! A fronteira com o núcleo é o crate `kangen-core` (estado, erros, config e
//! helpers de banco) e `kangen-shared` (tipos de domínio). Nada de regra de
//! negócio do núcleo (Agenda, Plantas, canvas) mora aqui.

pub mod backgrounds;
pub mod characters;
pub mod classes;
pub mod combat;
pub mod encounter_monsters;
pub mod feats;
pub mod items;
pub mod loot;
pub mod monster_spells;
pub mod monsters;
pub mod npcs;
pub mod species;
pub mod spells;
pub mod translate;

use axum::routing::{get, patch, post};
use axum::Router;
use kangen_core::state::AppState;

/// Cria o schema `rpg` e aplica as migrações do vertical, registradas em
/// `rpg._sqlx_migrations` para não colidir com o histórico do núcleo.
///
/// O histórico antigo (tabelas `dnd_*`, `characters`, `monsters`, ...) continua
/// em `crates/server/migrations`; só migrações *novas* do RPG nascem aqui.
pub async fn migrate(pool: &sqlx::PgPool) -> anyhow::Result<()> {
    use sqlx::migrate::Migrator;

    static MIGRATOR: Migrator = sqlx::migrate!("./migrations");

    sqlx::query("CREATE SCHEMA IF NOT EXISTS rpg")
        .execute(pool)
        .await?;

    let mut conn = pool.acquire().await?;
    sqlx::query("SET search_path TO rpg, public")
        .execute(&mut *conn)
        .await?;
    let result = MIGRATOR.run(&mut *conn).await;
    // Não deixa a preferência pelo schema `rpg` vazar para outras consultas
    // que reusarem esta conexão do pool.
    let reset = sqlx::query("SET search_path TO public")
        .execute(&mut *conn)
        .await;
    result?;
    reset?;
    Ok(())
}

/// Monta as rotas do perfil `dnd`. Os caminhos são relativos à raiz de
/// `/api/v1` (o kangen faz o merge antes do guard de token).
pub fn router() -> Router<AppState> {
    Router::new()
        // Encontros e loot de um card (campanha).
        .route(
            "/tasks/{task_id}/monsters",
            get(encounter_monsters::list_encounter_monsters)
                .post(encounter_monsters::add_encounter_monster),
        )
        .route(
            "/tasks/{task_id}/loot",
            get(loot::list_loot_items).post(loot::add_loot_item),
        )
        .route(
            "/loot-items/{id}",
            patch(loot::update_loot_item).delete(loot::delete_loot_item),
        )
        .route(
            "/encounter-monsters/{id}",
            patch(encounter_monsters::update_encounter_monster)
                .delete(encounter_monsters::delete_encounter_monster),
        )
        // Combate.
        .route(
            "/combats",
            get(combat::list_combats).post(combat::create_combat),
        )
        .route(
            "/combats/{id}",
            get(combat::get_combat)
                .patch(combat::update_combat)
                .delete(combat::delete_combat),
        )
        .route(
            "/combats/{id}/combatants",
            get(combat::list_combatants).post(combat::create_combatant),
        )
        .route(
            "/combats/{id}/initiative",
            axum::routing::post(combat::roll_initiative),
        )
        .route(
            "/combatants/{id}",
            patch(combat::update_combatant).delete(combat::delete_combatant),
        )
        .route(
            "/combats/{id}/loot",
            axum::routing::post(combat::give_loot_to_character),
        )
        .route(
            "/combatants/{id}/damage",
            axum::routing::post(combat::damage_combatant),
        )
        // Fichas de personagem e entries.
        .route(
            "/characters",
            get(characters::list_characters).post(characters::create_character),
        )
        .route(
            "/characters/{character_id}",
            patch(characters::update_character).delete(characters::delete_character),
        )
        .route(
            "/characters/{character_id}/entries",
            get(characters::list_entries).post(characters::create_entry),
        )
        .route(
            "/characters/{character_id}/entries/reconcile",
            post(characters::reconcile_entries),
        )
        .route(
            "/character-entries/{entry_id}",
            patch(characters::update_entry).delete(characters::delete_entry),
        )
        // Bestiário.
        .route(
            "/monsters",
            get(monsters::list_monsters).post(monsters::create_monster),
        )
        .route(
            "/monsters/{monster_id}",
            get(monsters::get_monster)
                .patch(monsters::update_monster)
                .delete(monsters::delete_monster),
        )
        .route(
            "/monsters/{monster_id}/duplicate",
            axum::routing::post(monsters::duplicate_monster),
        )
        .route(
            "/monsters/{monster_id}/translate",
            axum::routing::post(monsters::translate_monster),
        )
        .route(
            "/monsters/{monster_id}/translate-name",
            axum::routing::post(monsters::translate_monster_name),
        )
        .route(
            "/monsters/{monster_id}/spells",
            get(monster_spells::list_monster_spells).post(monster_spells::add_monster_spell),
        )
        .route(
            "/monster-spells/{link_id}",
            patch(monster_spells::update_monster_spell)
                .delete(monster_spells::delete_monster_spell),
        )
        // Magias.
        .route(
            "/spells",
            get(spells::list_spells).post(spells::create_spell),
        )
        .route(
            "/spells/{spell_id}",
            get(spells::get_spell)
                .patch(spells::update_spell)
                .delete(spells::delete_spell),
        )
        .route(
            "/spells/{spell_id}/duplicate",
            axum::routing::post(spells::duplicate_spell),
        )
        .route(
            "/spells/{spell_id}/translate",
            axum::routing::post(spells::translate_spell),
        )
        // Catálogos do livro.
        .route("/classes", get(classes::list_classes))
        .route(
            "/classes/{class_id}",
            get(classes::get_class).patch(classes::update_class),
        )
        .route(
            "/classes/{class_id}/translate",
            axum::routing::post(classes::translate_class),
        )
        .route("/species", get(species::list_species))
        .route(
            "/species/{species_id}",
            get(species::get_species).patch(species::update_species),
        )
        .route(
            "/species/{species_id}/translate",
            axum::routing::post(species::translate_species),
        )
        .route("/backgrounds", get(backgrounds::list_backgrounds))
        .route(
            "/backgrounds/{background_id}",
            get(backgrounds::get_background).patch(backgrounds::update_background),
        )
        .route(
            "/backgrounds/{background_id}/translate",
            axum::routing::post(backgrounds::translate_background),
        )
        .route("/feats", get(feats::list_feats))
        .route(
            "/feats/{feat_id}",
            get(feats::get_feat).patch(feats::update_feat),
        )
        .route(
            "/feats/{feat_id}/translate",
            axum::routing::post(feats::translate_feat),
        )
        .route("/items", get(items::list_items))
        .route(
            "/items/{item_id}",
            get(items::get_item).patch(items::update_item),
        )
        .route(
            "/items/{item_id}/translate",
            axum::routing::post(items::translate_item),
        )
        // NPCs (ficha presa a um card de campanha).
        .route("/npcs", get(npcs::list_sheets))
        .route(
            "/npcs/{task_id}",
            get(npcs::get_sheet).put(npcs::upsert_sheet),
        )
        .route(
            "/npcs/{task_id}/spells",
            get(npcs::list_npc_spells).post(npcs::add_npc_spell),
        )
        .route(
            "/npc-spells/{link_id}",
            patch(npcs::update_npc_spell).delete(npcs::delete_npc_spell),
        )
}
