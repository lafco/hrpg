//! Infraestrutura do app: estado, erros, config, helpers de banco e eventos.
//!
//! Este crate é a "cola" de runtime: estado da aplicação, erros, configuração,
//! helpers de banco e os tipos de evento. Os tipos de domínio continuam em
//! `hrpg-shared`; aqui só mora o que um handler precisa para existir.
//!
//! Regra: nada de regra de negócio aqui. Se só as rotas usam, fica do lado delas.

pub mod config;
pub mod db;
pub mod error;
pub mod state;

pub use config::{Config, TranslateConfig};
pub use db::{
    campaign_of_card, campaign_of_checklist_item, campaign_of_comment, ensure_campaign,
    is_empty_object, push_translation, validate_catalog_translation,
};
pub use error::{AppError, AppResult};
pub use state::AppState;
