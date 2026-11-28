use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::Json;
use hrpg_shared::{Action, Campaign, ChangeEvent, CreateCampaign, Entity, UpdateCampaign};
use sqlx::{QueryBuilder, Sqlite};
use uuid::Uuid;

use crate::error::{AppError, AppResult};
use crate::state::AppState;

/// Paleta padrão para novos campanhas (a cor escolhida é atribuída em rodízio).
const CAMPAIGN_COLORS: [&str; 8] = [
    "#4f8cff", "#22c55e", "#f59e0b", "#ef4444", "#a855f7", "#14b8a6", "#ec4899", "#eab308",
];

/// Lista os campanhas ativos, ordenados por `position`.
pub async fn list_campaigns(State(state): State<AppState>) -> AppResult<Json<Vec<Campaign>>> {
    let campaigns = sqlx::query_as::<_, Campaign>(
        "SELECT id, name, description, color, position, archived, is_notes, is_mesa, show_catalogs, created_at, updated_at \
         FROM campaigns WHERE archived = false ORDER BY position, created_at",
    )
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(campaigns))
}

/// Cria uma campanha. Sem `position`, vai para o fim da lista.
pub async fn create_campaign(
    State(state): State<AppState>,
    Json(payload): Json<CreateCampaign>,
) -> AppResult<(StatusCode, Json<Campaign>)> {
    let name = payload.name.trim();
    if name.is_empty() {
        return Err(AppError::BadRequest("nome é obrigatório".into()));
    }

    let position = match payload.position {
        Some(position) => position,
        None => next_position(&state).await?,
    };

    let color = match payload.color {
        Some(color) => color,
        None => default_color(&state).await?,
    };

    let campaign = sqlx::query_as::<_, Campaign>(
        "INSERT INTO campaigns (id, name, description, color, position) \
         VALUES ($1, $2, $3, $4, $5) \
         RETURNING id, name, description, color, position, archived, is_notes, is_mesa, show_catalogs, created_at, updated_at",
    )
    .bind(Uuid::new_v4())
    .bind(name)
    .bind(payload.description.unwrap_or_default())
    .bind(color)
    .bind(position)
    .fetch_one(&state.pool)
    .await?;

    // Campanha nova já nasce com as colunas do acervo do livro (Background,
    // Classes, Locais…). NPCs, Encontros e equipamento não estão na lista: os
    // dois primeiros vivem no campanha da Mesa e o item é do catálogo.
    // Toda campanha nova nasce com as colunas do acervo do livro.
    {
        for (position, name) in hrpg_shared::DND_SECTION_NAMES.iter().enumerate() {
            sqlx::query(
                "INSERT INTO sections (id, campaign_id, name, position) VALUES ($1, $2, $3, $4)",
            )
            .bind(Uuid::new_v4())
            .bind(campaign.id)
            .bind(*name)
            .bind(position as f64)
            .execute(&state.pool)
            .await?;
        }
    }

    state.publish(ChangeEvent::new(
        Entity::Campaign,
        Action::Created,
        Some(campaign.id),
        campaign.id,
    ));

    Ok((StatusCode::CREATED, Json(campaign)))
}

/// Busca uma campanha por id (inclui arquivados).
pub async fn get_campaign(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<Json<Campaign>> {
    let campaign = sqlx::query_as::<_, Campaign>(
        "SELECT id, name, description, color, position, archived, is_notes, is_mesa, show_catalogs, created_at, updated_at \
         FROM campaigns WHERE id = $1",
    )
    .bind(id)
    .fetch_optional(&state.pool)
    .await?
    .ok_or(AppError::NotFound)?;

    Ok(Json(campaign))
}

/// Atualiza parcialmente uma campanha (inclui arquivar/desarquivar).
pub async fn update_campaign(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
    Json(payload): Json<UpdateCampaign>,
) -> AppResult<Json<Campaign>> {
    let mut qb = QueryBuilder::<Sqlite>::new("UPDATE campaigns SET updated_at = CURRENT_TIMESTAMP");

    if let Some(name) = payload.name {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(AppError::BadRequest("nome é obrigatório".into()));
        }
        qb.push(", name = ").push_bind(name);
    }
    if let Some(description) = payload.description {
        qb.push(", description = ").push_bind(description);
    }
    if let Some(color) = payload.color {
        qb.push(", color = ").push_bind(color);
    }
    if let Some(archived) = payload.archived {
        qb.push(", archived = ").push_bind(archived);
    }
    if let Some(position) = payload.position {
        qb.push(", position = ").push_bind(position);
    }
    if let Some(show_catalogs) = payload.show_catalogs {
        qb.push(", show_catalogs = ").push_bind(show_catalogs);
    }

    qb.push(" WHERE id = ").push_bind(id);
    qb.push(" RETURNING id, name, description, color, position, archived, is_notes, is_mesa, show_catalogs, created_at, updated_at");

    let campaign = qb
        .build_query_as::<Campaign>()
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)?;

    state.publish(ChangeEvent::new(
        Entity::Campaign,
        Action::Updated,
        Some(campaign.id),
        campaign.id,
    ));

    Ok(Json(campaign))
}

/// Remove uma campanha e (por cascata) suas seções e cards. A campanha interno
/// da Mesa não sai: os NPCs e encontros vivem nele.
pub async fn delete_campaign(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<StatusCode> {
    let is_mesa = sqlx::query_scalar::<_, bool>("SELECT is_mesa FROM campaigns WHERE id = $1")
        .bind(id)
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)?;
    if is_mesa {
        return Err(AppError::BadRequest(
            "o campanha interno da Mesa não pode ser removido".into(),
        ));
    }

    let result = sqlx::query("DELETE FROM campaigns WHERE id = $1")
        .bind(id)
        .execute(&state.pool)
        .await?;

    if result.rows_affected() == 0 {
        return Err(AppError::NotFound);
    }

    state.publish(ChangeEvent::new(
        Entity::Campaign,
        Action::Deleted,
        Some(id),
        id,
    ));

    Ok(StatusCode::NO_CONTENT)
}

async fn next_position(state: &AppState) -> AppResult<f64> {
    let next = sqlx::query_scalar::<_, f64>(
        "SELECT CAST(COALESCE(MAX(position), 0) AS REAL) + 1 FROM campaigns",
    )
    .fetch_one(&state.pool)
    .await?;
    Ok(next)
}

/// Cor padrão para um novo campanha, escolhida em rodízio pela paleta.
async fn default_color(state: &AppState) -> AppResult<String> {
    let count = sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM campaigns")
        .fetch_one(&state.pool)
        .await?;
    Ok(CAMPAIGN_COLORS[(count as usize) % CAMPAIGN_COLORS.len()].to_string())
}
