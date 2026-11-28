use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::Json;
use hrpg_shared::{
    Action, ChangeEvent, ChecklistItem, CreateChecklistItem, Entity, UpdateChecklistItem,
};
use sqlx::{QueryBuilder, Sqlite};
use uuid::Uuid;

use crate::error::{AppError, AppResult};
use crate::state::AppState;

const RETURNING: &str = "RETURNING id, card_id, content, done, position, created_at, updated_at";

/// Lista os itens de checklist de uma card.
pub async fn list_checklist(
    State(state): State<AppState>,
    Path(card_id): Path<Uuid>,
) -> AppResult<Json<Vec<ChecklistItem>>> {
    let items = sqlx::query_as::<_, ChecklistItem>(
        "SELECT id, card_id, content, done, position, created_at, updated_at \
         FROM checklist_items WHERE card_id = $1 ORDER BY position, created_at",
    )
    .bind(card_id)
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(items))
}

/// Lista todos os itens de checklist dos cards de uma campanha.
/// Usado pelo front para mostrar o progresso do checklist nos cards.
pub async fn list_campaign_checklist(
    State(state): State<AppState>,
    Path(campaign_id): Path<Uuid>,
) -> AppResult<Json<Vec<ChecklistItem>>> {
    super::ensure_campaign(&state.pool, campaign_id).await?;

    let items = sqlx::query_as::<_, ChecklistItem>(
        "SELECT ci.id, ci.card_id, ci.content, ci.done, ci.position, ci.created_at, ci.updated_at \
         FROM checklist_items ci \
         JOIN cards t ON t.id = ci.card_id \
         WHERE t.campaign_id = $1 \
         ORDER BY ci.card_id, ci.position, ci.created_at",
    )
    .bind(campaign_id)
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(items))
}

/// Lista todos os itens de checklist de todas os cards.
/// Usado pela Agenda, que exibe cards de todos os campanhas.
pub async fn list_all_checklist(
    State(state): State<AppState>,
) -> AppResult<Json<Vec<ChecklistItem>>> {
    let items = sqlx::query_as::<_, ChecklistItem>(
        "SELECT id, card_id, content, done, position, created_at, updated_at \
         FROM checklist_items ORDER BY card_id, position, created_at",
    )
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(items))
}

/// Adiciona um item ao checklist (no fim, sem `position`).
pub async fn create_checklist_item(
    State(state): State<AppState>,
    Path(card_id): Path<Uuid>,
    Json(payload): Json<CreateChecklistItem>,
) -> AppResult<(StatusCode, Json<ChecklistItem>)> {
    let campaign_id = super::campaign_of_card(&state.pool, card_id).await?;

    let content = payload.content.trim();
    if content.is_empty() {
        return Err(AppError::BadRequest("conteúdo é obrigatório".into()));
    }

    let position = match payload.position {
        Some(position) => position,
        None => {
            sqlx::query_scalar::<_, f64>(
                "SELECT CAST(COALESCE(MAX(position), 0) AS REAL) + 1 FROM checklist_items WHERE card_id = $1",
            )
            .bind(card_id)
            .fetch_one(&state.pool)
            .await?
        }
    };

    let item = sqlx::query_as::<_, ChecklistItem>(
        "INSERT INTO checklist_items (id, card_id, content, position) VALUES ($1, $2, $3, $4) \
         RETURNING id, card_id, content, done, position, created_at, updated_at",
    )
    .bind(Uuid::new_v4())
    .bind(card_id)
    .bind(content)
    .bind(position)
    .fetch_one(&state.pool)
    .await?;

    state.publish(ChangeEvent::new(
        Entity::ChecklistItem,
        Action::Created,
        Some(campaign_id),
        item.id,
    ));

    Ok((StatusCode::CREATED, Json(item)))
}

/// Atualiza um item (conteúdo, `done`, `position`).
pub async fn update_checklist_item(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
    Json(payload): Json<UpdateChecklistItem>,
) -> AppResult<Json<ChecklistItem>> {
    let mut qb =
        QueryBuilder::<Sqlite>::new("UPDATE checklist_items SET updated_at = CURRENT_TIMESTAMP");

    if let Some(content) = payload.content {
        let content = content.trim().to_string();
        if content.is_empty() {
            return Err(AppError::BadRequest("conteúdo é obrigatório".into()));
        }
        qb.push(", content = ").push_bind(content);
    }
    if let Some(done) = payload.done {
        qb.push(", done = ").push_bind(done);
    }
    if let Some(position) = payload.position {
        qb.push(", position = ").push_bind(position);
    }

    qb.push(" WHERE id = ").push_bind(id);
    qb.push(" ");
    qb.push(RETURNING);

    let item = qb
        .build_query_as::<ChecklistItem>()
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)?;

    let campaign_id = super::campaign_of_card(&state.pool, item.card_id).await?;
    state.publish(ChangeEvent::new(
        Entity::ChecklistItem,
        Action::Updated,
        Some(campaign_id),
        item.id,
    ));

    Ok(Json(item))
}

/// Remove um item do checklist.
pub async fn delete_checklist_item(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<StatusCode> {
    let campaign_id = super::campaign_of_checklist_item(&state.pool, id).await?;

    let result = sqlx::query("DELETE FROM checklist_items WHERE id = $1")
        .bind(id)
        .execute(&state.pool)
        .await?;

    if result.rows_affected() == 0 {
        return Err(AppError::NotFound);
    }

    state.publish(ChangeEvent::new(
        Entity::ChecklistItem,
        Action::Deleted,
        Some(campaign_id),
        id,
    ));

    Ok(StatusCode::NO_CONTENT)
}
