mod canvas;
mod categories;
mod checklist;
mod comments;
mod health;
mod journal;
mod campaigns;
mod sections;
mod cards;
mod uploads;

// Só o modo sem `embed` serve os arquivos do disco.
#[cfg(not(feature = "embed"))]
use axum::http::{header, StatusCode};
#[cfg(not(feature = "embed"))]
use axum::response::{IntoResponse, Response};
use axum::routing::{get, patch};
use axum::Router;
use tower_http::services::ServeDir;
use tower_http::trace::TraceLayer;

use crate::auth;
use crate::error::AppError;
use crate::state::AppState;
use crate::ws;

/// Monta o roteador da aplicação.
pub fn router(state: AppState) -> Router {
    // Rotas de API protegidas pelo guard de token (quando APP_TOKEN está definido).
    let api = Router::new()
        .route(
            "/campaigns",
            get(campaigns::list_projects).post(campaigns::create_project),
        )
        .route(
            "/campaigns/{campaign_id}",
            get(campaigns::get_project)
                .patch(campaigns::update_project)
                .delete(campaigns::delete_project),
        )
        .route(
            "/campaigns/{campaign_id}/sections",
            get(sections::list_sections).post(sections::create_section),
        )
        .route(
            "/campaigns/{campaign_id}/cards",
            get(cards::list_tasks).post(cards::create_task),
        )
        .route("/cards", get(cards::list_all_tasks))
        .route("/categories", get(categories::list_categories))
        .route("/task-categories", get(categories::list_task_categories))
        .route(
            "/campaigns/{campaign_id}/categories",
            get(categories::list_project_categories).post(categories::create_category),
        )
        .route(
            "/categories/{category_id}",
            patch(categories::update_category).delete(categories::delete_category),
        )
        .route(
            "/cards/{card_id}/categories/{category_id}",
            axum::routing::put(categories::attach_category).delete(categories::detach_category),
        )
        .route("/checklist-items", get(checklist::list_all_checklist))
        .route(
            "/campaigns/{campaign_id}/checklist-items",
            get(checklist::list_project_checklist),
        )
        .route(
            "/sections/{section_id}",
            patch(sections::update_section).delete(sections::delete_section),
        )
        .route(
            "/cards/{card_id}",
            get(cards::get_task)
                .patch(cards::update_task)
                .delete(cards::delete_task),
        )
        .route(
            "/cards/{card_id}/comments",
            get(comments::list_comments).post(comments::create_comment),
        )
        .route(
            "/cards/{card_id}/checklist",
            get(checklist::list_checklist).post(checklist::create_checklist_item),
        )
        .route(
            "/comments/{comment_id}",
            patch(comments::update_comment).delete(comments::delete_comment),
        )
        .route(
            "/journal",
            get(journal::list_entries).post(journal::create_entry),
        )
        .route(
            "/journal/{id}",
            patch(journal::update_entry).delete(journal::delete_entry),
        )
        .route("/journal-links", get(journal::list_links))
        .route(
            "/journal/{entry_id}/links",
            axum::routing::post(journal::create_link),
        )
        .route(
            "/journal-links/{link_id}",
            axum::routing::delete(journal::delete_link),
        )
        .route(
            "/checklist/{item_id}",
            patch(checklist::update_checklist_item).delete(checklist::delete_checklist_item),
        )
        .route(
            "/canvases",
            get(canvas::list_canvases).post(canvas::create_canvas),
        )
        .route(
            "/canvases/{canvas_id}",
            get(canvas::get_canvas)
                .patch(canvas::update_canvas)
                .delete(canvas::delete_canvas),
        )
        .route("/canvases/{canvas_id}/graph", get(canvas::get_graph))
        .route(
            "/canvases/{canvas_id}/nodes",
            axum::routing::post(canvas::create_node),
        )
        .route(
            "/canvases/{canvas_id}/edges",
            axum::routing::post(canvas::create_edge),
        )
        .route(
            "/canvas-nodes/{node_id}",
            patch(canvas::update_node).delete(canvas::delete_node),
        )
        .route(
            "/canvas-edges/{edge_id}",
            patch(canvas::update_edge).delete(canvas::delete_edge),
        )
        .route(
            "/canvases/{canvas_id}/strokes",
            axum::routing::post(canvas::create_stroke),
        )
        .route(
            "/canvas-strokes/{stroke_id}",
            axum::routing::delete(canvas::delete_stroke),
        )
        .route("/uploads", axum::routing::post(uploads::upload_image))
        // Vertical do RPG: catálogos, fichas, encontros e combate.
        .merge(hrpg::router())
        .layer(axum::extract::DefaultBodyLimit::max(
            uploads::MAX_UPLOAD_BYTES,
        ))
        // Caminhos de API desconhecidos respondem JSON, não o SPA.
        .fallback(api_not_found)
        // O guard se aplica às rotas acima; `/ws` é adicionado depois para não
        // exigir cabeçalho (o navegador não envia headers em WebSocket).
        .route_layer(axum::middleware::from_fn_with_state(
            state.clone(),
            auth::require_token,
        ))
        .route("/ws", get(ws::ws_handler));

    let mut app = Router::new()
        .route("/health", get(health::health))
        .nest("/api/v1", api)
        // Imagens enviadas (canvas). Sem auth: são arquivos estáticos, e o
        // SPA já os referencia direto por `<img src>`.
        .nest_service("/media", ServeDir::new(state.config.media_dir.clone()));

    // SPA: serve os assets de `web/dist/assets` e cai para `index.html`
    // (status 200) em qualquer rota do cliente.
    // Com a SPA embutida (feature `embed`) os arquivos vêm do binário e o
    // `STATIC_DIR` não é consultado.
    #[cfg(feature = "embed")]
    {
        let _ = &state;
        app = app.fallback(get(crate::embedded::serve));
        return app
            .layer(TraceLayer::new_for_http())
            .with_state(state);
    }

    #[cfg(not(feature = "embed"))]
    match state.config.static_dir.clone() {
        Some(dir) => {
            let assets_dir = dir.join("assets");
            let index_file = dir.join("index.html");
            let mobile_file = dir.join("mobile.html");
            let mobile_sw_file = dir.join("mobile/sw.js");
            let mobile_manifest_file = dir.join("mobile/manifest.webmanifest");
            let mobile_icons_dir = dir.join("mobile/icons");
            app = app
                .nest_service("/assets", ServeDir::new(assets_dir))
                .route("/mobile", get(move || serve_mobile(mobile_file.clone())))
                // PWA da Agenda: rotas explícitas porque o fallback entregaria
                // o index.html do desktop (conteúdo errado para estes paths).
                .route(
                    "/mobile/manifest.webmanifest",
                    get(move || serve_manifest(mobile_manifest_file.clone())),
                )
                .route(
                    "/mobile/sw.js",
                    get(move || serve_sw(mobile_sw_file.clone())),
                )
                .nest_service("/mobile/icons", ServeDir::new(mobile_icons_dir))
                .fallback(get(move || serve_index(index_file.clone())));
        }
        None => {
            app = app.fallback(static_disabled);
        }
    }

    #[cfg(not(feature = "embed"))]
    {
        app.layer(TraceLayer::new_for_http()).with_state(state)
    }
}

async fn api_not_found() -> AppError {
    AppError::NotFound
}

#[cfg(not(feature = "embed"))]
async fn static_disabled() -> impl IntoResponse {
    (
        StatusCode::NOT_FOUND,
        "SPA não compilada. Rode `npm run build` em web/ (ou defina STATIC_DIR).",
    )
}

/// Serve o `index.html` do SPA com `Cache-Control: no-cache`: o navegador
/// sempre revalida, então um rebuild do frontend aparece na próxima recarga
/// (sem ficar preso num HTML antigo que aponta para assets já removidos).
#[cfg(not(feature = "embed"))]
async fn serve_index(file: std::path::PathBuf) -> Response {
    match tokio::fs::read(&file).await {
        Ok(bytes) => (
            [
                (header::CONTENT_TYPE, "text/html; charset=utf-8"),
                (header::CACHE_CONTROL, "no-cache"),
            ],
            bytes,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

/// Serve a interface mobile (a Agenda) em `/mobile`.
///
/// O `no-cache` faz o navegador revalidar o HTML a cada abertura — a UI vem
/// do servidor, então versões novas devem aparecer sem hard refresh.
#[cfg(not(feature = "embed"))]
async fn serve_mobile(file: std::path::PathBuf) -> Response {
    match tokio::fs::read(&file).await {
        Ok(bytes) => (
            [
                (header::CONTENT_TYPE, "text/html; charset=utf-8"),
                (header::CACHE_CONTROL, "no-cache"),
            ],
            bytes,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

/// Serve o service worker do PWA em `/mobile/sw.js`.
///
/// O cabeçalho `Service-Worker-Allowed` amplia o escopo padrão (que seria
/// `/mobile/`, o diretório do script) para `/mobile` — a página vive em
/// `/mobile`, sem barra final. O `no-cache` faz o navegador revalidar o SW a
/// cada abertura, então versões novas entram sem hard refresh.
#[cfg(not(feature = "embed"))]
async fn serve_sw(file: std::path::PathBuf) -> Response {
    match tokio::fs::read(&file).await {
        Ok(bytes) => (
            [
                (
                    header::CONTENT_TYPE,
                    "application/javascript; charset=utf-8",
                ),
                (header::CACHE_CONTROL, "no-cache"),
                (
                    header::HeaderName::from_static("service-worker-allowed"),
                    "/mobile",
                ),
            ],
            bytes,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

/// Serve o manifest do PWA em `/mobile/manifest.webmanifest`.
#[cfg(not(feature = "embed"))]
async fn serve_manifest(file: std::path::PathBuf) -> Response {
    match tokio::fs::read(&file).await {
        Ok(bytes) => (
            [
                (header::CONTENT_TYPE, "application/manifest+json"),
                (header::CACHE_CONTROL, "no-cache"),
            ],
            bytes,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

// Helpers de banco compartilhados com o vertical do RPG.
pub use hrpg_core::{
    ensure_project, project_of_checklist_item, project_of_comment, project_of_task,
};
