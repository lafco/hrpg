use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::Json;
use chrono::Utc;
use hrpg_shared::{
    is_valid_recurrence_freq, next_occurrence, Action, Card, ChangeEvent, CreateCard, Entity,
    UpdateCard,
};
use serde::Deserialize;
use sqlx::{QueryBuilder, Sqlite};
use uuid::Uuid;

use crate::error::{AppError, AppResult};
use crate::state::AppState;

/// Filtros da listagem de cards.
#[derive(Debug, Default, Deserialize)]
pub struct TaskFilter {
    /// Busca textual (full-text + substring no título), sem acento dos dois
    /// lados (`regiao` acha `Região`).
    #[serde(default)]
    pub q: Option<String>,
    #[serde(default)]
    pub completed: Option<bool>,
}

/// Lista os cards de uma campanha. Seções vêm primeiro (por `position`),
/// cards sem seção (`inbox`) no topo; dentro de cada seção, por `position`.
/// Aceita filtros de busca e conclusão.
pub async fn list_cards(
    State(state): State<AppState>,
    Path(campaign_id): Path<Uuid>,
    Query(filter): Query<TaskFilter>,
) -> AppResult<Json<Vec<Card>>> {
    super::ensure_campaign(&state.pool, campaign_id).await?;

    let mut qb = QueryBuilder::<Sqlite>::new(
        "SELECT t.* \
         FROM cards t \
         LEFT JOIN sections s ON s.id = t.section_id \
         WHERE t.campaign_id = ",
    );
    qb.push_bind(campaign_id);

    if let Some(completed) = filter.completed {
        qb.push(" AND t.completed = ").push_bind(completed);
    }
    if let Some(query) = filter
        .q
        .as_ref()
        .map(|q| q.trim())
        .filter(|q| !q.is_empty())
    {
        // SQLite não tem full-text nem `unaccent`: a busca é `LIKE` sem
        // distinção de caixa sobre o título e a nota. Busca sem acento não
        // encontra texto acentuado (era o papel do `unaccent`).
        qb.push(" AND (lower(t.title) LIKE '%' || lower(")
            .push_bind(query.to_string())
            .push(") || '%' OR lower(COALESCE(t.notes, '')) LIKE '%' || lower(")
            .push_bind(query.to_string())
            .push(") || '%')");
    }

    qb.push(" ORDER BY s.position NULLS FIRST, t.position, t.created_at");

    let cards = qb.build_query_as::<Card>().fetch_all(&state.pool).await?;

    Ok(Json(cards))
}

/// Lista todas os cards de todos os campanhas (para a Agenda).
pub async fn list_all_cards(State(state): State<AppState>) -> AppResult<Json<Vec<Card>>> {
    let cards = sqlx::query_as::<_, Card>(
        "SELECT * FROM cards ORDER BY due_date NULLS LAST, due_position, created_at",
    )
    .fetch_all(&state.pool)
    .await?;

    Ok(Json(cards))
}

/// Busca uma card por id.
pub async fn get_card(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<Json<Card>> {
    let card = fetch_card(&state, id).await?;
    Ok(Json(card))
}

/// Cria uma card. Sem `position`, vai para o fim da seção alvo.
pub async fn create_card(
    State(state): State<AppState>,
    Path(campaign_id): Path<Uuid>,
    Json(payload): Json<CreateCard>,
) -> AppResult<(StatusCode, Json<Card>)> {
    super::ensure_campaign(&state.pool, campaign_id).await?;

    let title = payload.title.trim();
    if title.is_empty() {
        return Err(AppError::BadRequest("título é obrigatório".into()));
    }

    if let Some(section_id) = payload.section_id {
        ensure_section_in_project(&state, section_id, campaign_id).await?;
    }

    if let Some(campaign_tag_id) = payload.campaign_tag_id {
        super::ensure_campaign(&state.pool, campaign_tag_id).await?;
    }

    if let Some(place_id) = payload.place_id {
        ensure_place_valid(&state, place_id, campaign_id, payload.campaign_tag_id, None).await?;
    }

    if let Some(freq) = payload.recurrence_freq.as_deref() {
        if !is_valid_recurrence_freq(freq) {
            return Err(AppError::BadRequest(
                "frequência de recorrência inválida".into(),
            ));
        }
    }
    let recurrence_interval = payload.recurrence_interval.unwrap_or(1);
    if recurrence_interval < 1 {
        return Err(AppError::BadRequest(
            "intervalo de recorrência deve ser >= 1".into(),
        ));
    }

    let position = match payload.position {
        Some(position) => position,
        None => {
            sqlx::query_scalar::<_, f64>(
                "SELECT CAST(COALESCE(MAX(position), 0) AS REAL) + 1 FROM cards \
                 WHERE campaign_id = $1 AND section_id IS NOT DISTINCT FROM $2",
            )
            .bind(campaign_id)
            .bind(payload.section_id)
            .fetch_one(&state.pool)
            .await?
        }
    };

    let due_position = match payload.due_position {
        Some(due_position) => due_position,
        None => match payload.due_date {
            Some(due_date) => {
                sqlx::query_scalar::<_, f64>(
                    "SELECT CAST(COALESCE(MAX(due_position), 0) AS REAL) + 1 FROM cards WHERE due_date = $1",
                )
                .bind(due_date)
                .fetch_one(&state.pool)
                .await?
            }
            None => 0.0,
        },
    };

    let card = sqlx::query_as::<_, Card>(
        "INSERT INTO cards \
            (id, campaign_id, campaign_tag_id, section_id, title, notes, due_date, position, \
             due_position, recurrence_freq, recurrence_interval, parent_card_id, \
             monster_count, place_id, loot_gold) \
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15) \
         RETURNING *",
    )
    .bind(Uuid::new_v4())
    .bind(campaign_id)
    .bind(payload.campaign_tag_id)
    .bind(payload.section_id)
    .bind(title)
    .bind(payload.notes.unwrap_or_default())
    .bind(payload.due_date)
    .bind(position)
    .bind(due_position)
    .bind(payload.recurrence_freq)
    .bind(recurrence_interval)
    .bind(payload.parent_card_id)
    .bind(payload.monster_count.unwrap_or(0))
    .bind(payload.place_id)
    .bind(payload.loot_gold.unwrap_or(0).max(0))
    .fetch_one(&state.pool)
    .await?;

    state.publish(ChangeEvent::new(
        Entity::Card,
        Action::Created,
        Some(campaign_id),
        card.id,
    ));

    Ok((StatusCode::CREATED, Json(card)))
}

/// Atualiza parcialmente uma card. Mover de seção é feito aqui via
/// `section_id` + `position`; concluir/reabrir via `completed`.
pub async fn update_card(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
    Json(payload): Json<UpdateCard>,
) -> AppResult<Json<Card>> {
    // Carrega o estado atual (para validar e para 404).
    let current = fetch_card(&state, id).await?;

    // Primeira conclusão: sem posição explícita, entra no topo da coluna Done.
    let completing = payload.completed == Some(true) && !current.completed;

    // Concluir uma card recorrente encerra a ocorrência atual e gera a
    // próxima como um novo card (veja o bloco após o UPDATE).
    let is_recurring_completion = completing;

    // Migrar para outro campanha (troca de `campaign_id`): vai para a Inbox do destino.
    let moving_project = payload
        .campaign_id
        .filter(|pid| *pid != current.campaign_id);

    // Mudança de dia no calendário: sem `due_position` explícito, entra no fim
    // do novo dia (o board e a Agenda têm ordens independentes).
    let due_date_changed = match payload.due_date {
        Some(Some(date)) => Some(date) != current.due_date,
        Some(None) => current.due_date.is_some(),
        None => false,
    };

    let mut qb = QueryBuilder::<Sqlite>::new("UPDATE cards SET updated_at = CURRENT_TIMESTAMP");

    if let Some(title) = payload.title {
        let title = title.trim().to_string();
        if title.is_empty() {
            return Err(AppError::BadRequest("título é obrigatório".into()));
        }
        qb.push(", title = ").push_bind(title);
    }
    if let Some(notes) = payload.notes {
        qb.push(", notes = ").push_bind(notes);
    }
    if let Some(completed) = payload.completed {
        qb.push(", completed = ").push_bind(completed);
    }
    if let Some(monster_count) = payload.monster_count {
        if monster_count < 0 {
            return Err(AppError::BadRequest(
                "monstros não pode ser negativo".into(),
            ));
        }
        qb.push(", monster_count = ").push_bind(monster_count);
    }
    if let Some(campaign_tag_id) = payload.campaign_tag_id {
        if let Some(pid) = campaign_tag_id {
            super::ensure_campaign(&state.pool, pid).await?;
        }
        qb.push(", campaign_tag_id = ").push_bind(campaign_tag_id);
    }
    if let Some(gold) = payload.loot_gold {
        if gold < 0 {
            return Err(AppError::BadRequest(
                "o ouro do loot não pode ser negativo".into(),
            ));
        }
        qb.push(", loot_gold = ").push_bind(gold);
    }
    if let Some(done_position) = payload.done_position {
        qb.push(", done_position = ").push_bind(done_position);
    } else if completing {
        let done_project = moving_project.unwrap_or(current.campaign_id);
        let done_position = sqlx::query_scalar::<_, f64>(
            "SELECT CAST(COALESCE(MIN(done_position), 1) AS REAL) - 1 FROM cards \
             WHERE campaign_id = $1 AND completed AND id <> $2",
        )
        .bind(done_project)
        .bind(id)
        .fetch_one(&state.pool)
        .await?;
        qb.push(", done_position = ").push_bind(done_position);
    }
    if moving_project.is_none() {
        if let Some(position) = payload.position {
            qb.push(", position = ").push_bind(position);
        }
    }
    if let Some(due_date) = payload.due_date {
        qb.push(", due_date = ").push_bind(due_date);
    }
    if let Some(due_position) = payload.due_position {
        qb.push(", due_position = ").push_bind(due_position);
    } else if due_date_changed {
        if let Some(Some(date)) = payload.due_date {
            let due_position = sqlx::query_scalar::<_, f64>(
                "SELECT CAST(COALESCE(MAX(due_position), 0) AS REAL) + 1 FROM cards \
                 WHERE due_date = $1 AND id <> $2",
            )
            .bind(date)
            .bind(id)
            .fetch_one(&state.pool)
            .await?;
            qb.push(", due_position = ").push_bind(due_position);
        }
    }
    if let Some(freq) = payload.recurrence_freq {
        if let Some(value) = freq.as_deref() {
            if !is_valid_recurrence_freq(value) {
                return Err(AppError::BadRequest(
                    "frequência de recorrência inválida".into(),
                ));
            }
        }
        qb.push(", recurrence_freq = ").push_bind(freq);
    }
    if let Some(interval) = payload.recurrence_interval {
        if interval < 1 {
            return Err(AppError::BadRequest(
                "intervalo de recorrência deve ser >= 1".into(),
            ));
        }
        qb.push(", recurrence_interval = ").push_bind(interval);
    }
    if let Some(parent_card_id) = payload.parent_card_id {
        qb.push(", parent_card_id = ").push_bind(parent_card_id);
    }
    if let Some(place_id) = payload.place_id {
        // Na migração de campanha quem decide o local é o bloco abaixo: o
        // payload traz o local da campanha de origem, que não vale no destino.
        if moving_project.is_none() {
            if let Some(pid) = place_id {
                let campaign_tag_id = match payload.campaign_tag_id {
                    Some(value) => value,
                    None => current.campaign_tag_id,
                };
                ensure_place_valid(&state, pid, current.campaign_id, campaign_tag_id, Some(id))
                    .await?;
            }
            qb.push(", place_id = ").push_bind(place_id);
        }
    }
    if moving_project.is_none() {
        if let Some(section_id) = payload.section_id {
            if let Some(sid) = section_id {
                ensure_section_in_project(&state, sid, current.campaign_id).await?;
            }
            qb.push(", section_id = ").push_bind(section_id);
        }
    }

    // Migração entre campanhas: o card leva a coluna junto. Se o destino tem uma
    // coluna com o mesmo nome (Encontros -> Encontros, NPCs -> NPCs), o card
    // entra nela; sem equivalente, cai na Inbox. É o que mantém um encontro
    // migrado entre campanhas na aba Encontros da Mesa, em vez de virar um card
    // solto na Inbox. O local é reaproveitado quando o destino tem um card de
    // locais com o mesmo título.
    if let Some(campaign_id) = moving_project {
        super::ensure_campaign(&state.pool, campaign_id).await?;
        let section_id = match current.section_id {
            Some(section_id) => {
                sqlx::query_scalar::<_, Uuid>(
                    "SELECT destino.id FROM sections origem \
                 JOIN sections destino ON lower(destino.name) = lower(origem.name) \
                 WHERE origem.id = $1 AND destino.campaign_id = $2 \
                 ORDER BY destino.position \
                 LIMIT 1",
                )
                .bind(section_id)
                .bind(campaign_id)
                .fetch_optional(&state.pool)
                .await?
            }
            None => None,
        };
        let position = sqlx::query_scalar::<_, f64>(
            "SELECT CAST(COALESCE(MAX(position), 0) AS REAL) + 1 FROM cards \
             WHERE campaign_id = $1 AND section_id IS NOT DISTINCT FROM $2",
        )
        .bind(campaign_id)
        .bind(section_id)
        .fetch_one(&state.pool)
        .await?;
        qb.push(", campaign_id = ").push_bind(campaign_id);
        qb.push(", section_id = ").push_bind(section_id);
        // Local: o card de origem não existe no destino. Vale o card de mesmo
        // título nas colunas de locais (migrar entre campanhas do mesmo acervo);
        // sem equivalente, o encontro fica sem local.
        let place_id = match current.place_id {
            Some(place) => {
                sqlx::query_scalar::<_, Uuid>(
                    "SELECT destino.id FROM cards origem \
                 JOIN cards destino \
                   ON lower(trim(destino.title)) = lower(trim(origem.title)) \
                 JOIN sections secao ON secao.id = destino.section_id \
                 WHERE origem.id = $1 AND destino.campaign_id = $2 \
                   AND lower(secao.name) LIKE 'locais%' \
                 ORDER BY destino.position \
                 LIMIT 1",
                )
                .bind(place)
                .bind(campaign_id)
                .fetch_optional(&state.pool)
                .await?
            }
            None => None,
        };
        qb.push(", place_id = ").push_bind(place_id);
        qb.push(", position = ").push_bind(position);
    }

    qb.push(" WHERE id = ").push_bind(id);
    qb.push(" RETURNING *");

    let card = qb
        .build_query_as::<Card>()
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)?;

    // Categorias pertencem ao campanha: ao migrar de campanha, o card perde as
    // categorias antigas (que não existem no destino).
    if moving_project.is_some() {
        sqlx::query("DELETE FROM card_categories WHERE card_id = $1")
            .bind(id)
            .execute(&state.pool)
            .await?;
    }

    state.publish(ChangeEvent::new(
        Entity::Card,
        Action::Updated,
        Some(card.campaign_id),
        card.id,
    ));

    // Concluir uma card recorrente cria a próxima ocorrência como um novo
    // card, herdando os dados já atualizados (título, notas, seção, etc.) e
    // recebendo o próximo vencimento.
    if is_recurring_completion {
        if let Some(freq) = card.recurrence_freq.as_deref() {
            let anchor = card.due_date.unwrap_or_else(|| Utc::now().date_naive());
            if let Some(next_due) = next_occurrence(anchor, freq, card.recurrence_interval) {
                // O `id` vem de Rust: no SQLite não existe `DEFAULT
                // gen_random_uuid()`.
                let next = sqlx::query_as::<_, Card>(
                    "INSERT INTO cards \
                        (id, campaign_id, section_id, title, notes, due_date, position, \
                         due_position, recurrence_freq, recurrence_interval, parent_card_id) \
                     SELECT $3, campaign_id, section_id, title, notes, $2, position, \
                            CAST(COALESCE((SELECT MAX(due_position) FROM cards WHERE due_date = $2), 0) AS REAL) + 1, \
                            recurrence_freq, recurrence_interval, parent_card_id \
                     FROM cards WHERE id = $1 \
                     RETURNING *",
                )
                .bind(id)
                .bind(next_due)
                .bind(Uuid::new_v4())
                .fetch_one(&state.pool)
                .await?;

                // As categorias do card acompanham a recorrência.
                sqlx::query(
                    "INSERT INTO card_categories (card_id, category_id) \
                     SELECT $1, category_id FROM card_categories WHERE card_id = $2 \
                     ON CONFLICT DO NOTHING",
                )
                .bind(next.id)
                .bind(id)
                .execute(&state.pool)
                .await?;

                state.publish(ChangeEvent::new(
                    Entity::Card,
                    Action::Created,
                    Some(next.campaign_id),
                    next.id,
                ));
            }
        }
    }

    // Ao migrar, avisa também o campanha de origem.
    if moving_project.is_some() {
        state.publish(ChangeEvent::new(
            Entity::Card,
            Action::Updated,
            Some(current.campaign_id),
            card.id,
        ));
    }

    Ok(Json(card))
}

/// Remove uma card (cascata em comentários e checklist).
pub async fn delete_card(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> AppResult<StatusCode> {
    let campaign_id =
        sqlx::query_scalar::<_, Uuid>("DELETE FROM cards WHERE id = $1 RETURNING campaign_id")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?
            .ok_or(AppError::NotFound)?;

    state.publish(ChangeEvent::new(
        Entity::Card,
        Action::Deleted,
        Some(campaign_id),
        id,
    ));

    Ok(StatusCode::NO_CONTENT)
}

async fn fetch_card(state: &AppState, id: Uuid) -> AppResult<Card> {
    sqlx::query_as::<_, Card>("SELECT * FROM cards WHERE id = $1")
        .bind(id)
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AppError::NotFound)
}

async fn ensure_section_in_project(
    state: &AppState,
    section_id: Uuid,
    campaign_id: Uuid,
) -> AppResult<()> {
    let exists = sqlx::query_scalar::<_, bool>(
        "SELECT EXISTS(SELECT 1 FROM sections WHERE id = $1 AND campaign_id = $2)",
    )
    .bind(section_id)
    .bind(campaign_id)
    .fetch_one(&state.pool)
    .await?;

    if !exists {
        return Err(AppError::BadRequest(
            "seção não pertence ao campanha".into(),
        ));
    }
    Ok(())
}

/// O local do encontro é um card do campanha do card ou da campanha dele (os
/// encontros da Mesa moram no campanha interno e apontam para os locais da
/// campanha etiquetada); o card não pode ser local de si mesmo. `card_id` é
/// `None` na criação (o card ainda não existe).
async fn ensure_place_valid(
    state: &AppState,
    place_id: Uuid,
    campaign_id: Uuid,
    campaign_tag_id: Option<Uuid>,
    card_id: Option<Uuid>,
) -> AppResult<()> {
    if card_id == Some(place_id) {
        return Err(AppError::BadRequest(
            "o encontro não pode acontecer nele mesmo".into(),
        ));
    }

    let place_project =
        sqlx::query_scalar::<_, Uuid>("SELECT campaign_id FROM cards WHERE id = $1")
            .bind(place_id)
            .fetch_optional(&state.pool)
            .await?;

    let Some(place_project) = place_project else {
        return Err(AppError::BadRequest("local não existe".into()));
    };

    if place_project != campaign_id && Some(place_project) != campaign_tag_id {
        return Err(AppError::BadRequest(
            "local não pertence ao campanha nem à campanha".into(),
        ));
    }
    Ok(())
}
