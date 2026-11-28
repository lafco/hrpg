use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::Json;
use hrpg_shared::{
    Action, CardCategory, Category, ChangeEvent, CreateCategory, Entity, UpdateCategory,
};
use sqlx::{QueryBuilder, Sqlite};
use uuid::Uuid;

use crate::error::{AppError, AppResult};
use crate::state::AppState;

/// Paleta padrão para novas categorias (atribuída em rodízio).
const CATEGORY_COLORS: [&str; 8] = [
    "#4f8cff", "#22c55e", "#f59e0b", "#ef4444", "#a855f7", "#14b8a6", "#ec4899", "#eab308",
];

const RETURNING: &str = "RETURNING id, campaign_id, name, color, created_at, updated_at";

/// Lista todas as categorias (a visão de cards mostra todas as campanhas).
pub async fn list_categories(State(state): State<AppState>) -> AppResult<Json<Vec<Category>>> {
    let categories = sqlx::query_as::<_, Category>(
        "SELECT id, campaign_id, name, color, created_at, updated_at \
         FROM categories ORDER BY campaign_id, lower(name)",
    )
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(categories))
}

/// Lista as categorias de uma campanha (ordem alfabética).
pub async fn list_campaign_categories(
    State(state): State<AppState>,
    Path(campaign_id): Path<Uuid>,
) -> AppResult<Json<Vec<Category>>> {
    super::ensure_campaign(&state.pool, campaign_id).await?;

    let categories = sqlx::query_as::<_, Category>(
        "SELECT id, campaign_id, name, color, created_at, updated_at \
         FROM categories WHERE campaign_id = $1 ORDER BY lower(name)",
    )
    .bind(campaign_id)
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(categories))
}

/// Cria uma categoria no campanha.
pub async fn create_category(
    State(state): State<AppState>,
    Path(campaign_id): Path<Uuid>,
    Json(payload): Json<CreateCategory>,
) -> AppResult<(StatusCode, Json<Category>)> {
    super::ensure_campaign(&state.pool, campaign_id).await?;

    let name = payload.name.trim();
    if name.is_empty() {
        return Err(AppError::BadRequest("nome é obrigatório".into()));
    }

    let color = match payload.color {
        Some(color) => color,
        None => default_color(&state, campaign_id).await?,
    };

    let category = sqlx::query_as::<_, Category>(
        "INSERT INTO categories (id, campaign_id, name, color) VALUES ($1, $2, $3, $4) \
         RETURNING id, campaign_id, name, color, created_at, updated_at",
    )
    .bind(Uuid::new_v4())
    .bind(campaign_id)
    .bind(name)
    .bind(color)
    .fetch_one(&state.pool)
    .await?;

    state.publish(ChangeEvent::new(
        Entity::Category,
        Action::Created,
        Some(campaign_id),
        category.id,
    ));

    Ok((StatusCode::CREATED, Json(category)))
}

/// Atualiza parcialmente uma categoria.
pub async fn update_category(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
    Json(payload): Json<UpdateCategory>,
) -> AppResult<Json<Category>> {
    let mut qb =
        QueryBuilder::<Sqlite>::new("UPDATE categories SET updated_at = CURRENT_TIMESTAMP");

    if let Some(name) = payload.name {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(AppError::BadRequest("nome é obrigatório".into()));
        }
        qb.push(", name = ").push_bind(name);
    }
    if let Some(color) = payload.color {
        qb.push(", color = ").push_bind(color);
    }

    qb.push(" WHERE id = ").push_bind(id);
    qb.push(" ");
    qb.push(RETURNING);

    let category = qb
        .build_query_as::<Category>()
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)?;

    state.publish(ChangeEvent::new(
        Entity::Category,
        Action::Updated,
        Some(category.campaign_id),
        category.id,
    ));

    Ok(Json(category))
}

/// Remove uma categoria (some dos cards por cascata).
pub async fn delete_category(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<StatusCode> {
    let campaign_id =
        sqlx::query_scalar::<_, Uuid>("DELETE FROM categories WHERE id = $1 RETURNING campaign_id")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?
            .ok_or(AppError::NotFound)?;

    state.publish(ChangeEvent::new(
        Entity::Category,
        Action::Deleted,
        Some(campaign_id),
        id,
    ));

    Ok(StatusCode::NO_CONTENT)
}

/// Lista todas as associações card <-> categoria.
pub async fn list_card_categories(
    State(state): State<AppState>,
) -> AppResult<Json<Vec<CardCategory>>> {
    let rows =
        sqlx::query_as::<_, CardCategory>("SELECT card_id, category_id FROM card_categories")
            .fetch_all(&state.pool)
            .await?;

    Ok(Json(rows))
}

/// Aplica uma categoria a um card (idempotente).
pub async fn attach_category(
    State(state): State<AppState>,
    Path((card_id, category_id)): Path<(Uuid, Uuid)>,
) -> AppResult<StatusCode> {
    let campaign_id = super::campaign_of_card(&state.pool, card_id).await?;

    let category_campaign =
        sqlx::query_scalar::<_, Uuid>("SELECT campaign_id FROM categories WHERE id = $1")
            .bind(category_id)
            .fetch_optional(&state.pool)
            .await?;

    if category_campaign != Some(campaign_id) {
        return Err(AppError::BadRequest(
            "categoria não pertence ao campanha do card".into(),
        ));
    }

    sqlx::query(
        "INSERT INTO card_categories (card_id, category_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
    )
    .bind(card_id)
    .bind(category_id)
    .execute(&state.pool)
    .await?;

    state.publish(ChangeEvent::new(
        Entity::Card,
        Action::Updated,
        Some(campaign_id),
        card_id,
    ));

    Ok(StatusCode::NO_CONTENT)
}

/// Remove a categoria de um card.
pub async fn detach_category(
    State(state): State<AppState>,
    Path((card_id, category_id)): Path<(Uuid, Uuid)>,
) -> AppResult<StatusCode> {
    let campaign_id = super::campaign_of_card(&state.pool, card_id).await?;

    sqlx::query("DELETE FROM card_categories WHERE card_id = $1 AND category_id = $2")
        .bind(card_id)
        .bind(category_id)
        .execute(&state.pool)
        .await?;

    state.publish(ChangeEvent::new(
        Entity::Card,
        Action::Updated,
        Some(campaign_id),
        card_id,
    ));

    Ok(StatusCode::NO_CONTENT)
}

/// Cor padrão para uma nova categoria, escolhida em rodízio pela paleta.
async fn default_color(state: &AppState, campaign_id: Uuid) -> AppResult<String> {
    let count =
        sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM categories WHERE campaign_id = $1")
            .bind(campaign_id)
            .fetch_one(&state.pool)
            .await?;
    Ok(CATEGORY_COLORS[(count as usize) % CATEGORY_COLORS.len()].to_string())
}
