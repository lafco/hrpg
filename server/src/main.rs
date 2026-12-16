mod auth;
mod backup;
mod bootstrap;
mod config;
#[cfg(feature = "embed")]
mod embedded;
mod error;
#[cfg(feature = "janela")]
mod janela;
mod routes;
mod seed;
mod state;
mod ws;

use std::sync::Arc;

use anyhow::Context;
use sqlx::sqlite::{SqliteConnectOptions, SqlitePoolOptions};
use tokio::sync::broadcast;
use tracing_subscriber::EnvFilter;

use crate::config::Config;
use crate::state::AppState;

/// Nome do produto: um lugar só, para renomear o app sem caçar string.
const NOME: &str = "hrpg";

/// Versão compilada do binário: a tag da release, quando o build recebeu uma.
///
/// O workflow exporta `HRPG_VERSION` sempre (vazio fora de tag), então o
/// valor vazio precisa cair na versão do crate — e a tag chega como `v0.2.0`.
fn versao() -> &'static str {
    match option_env!("HRPG_VERSION").map(str::trim) {
        Some(tag) if !tag.is_empty() => tag.strip_prefix('v').unwrap_or(tag),
        _ => env!("CARGO_PKG_VERSION"),
    }
}

/// Texto de `--version` e `--help`, ou `None` para subir o servidor.
fn argumento_de_linha_de_comando() -> Option<String> {
    let argumento = std::env::args().nth(1)?;
    match argumento.as_str() {
        "--version" | "-V" | "version" => Some(format!(
            "{NOME} {} ({})",
            versao(),
            if cfg!(debug_assertions) {
                "debug"
            } else {
                "release"
            }
        )),
        "--help" | "-h" | "help" => Some(format!(
            // A linha do `--janela` só aparece quando a build tem a janela: é o
            // que o `scripts/package.sh` consulta para decidir se o atalho do
            // menu abre a janela ou o navegador.
            "{NOME} {} — servidor de mesa (API, SPA e banco SQLite num binário)\n\n\
             Uso: {NOME} {}\n\n\
             {}\
             Variáveis:\n  \
             DATABASE_URL   arquivo do banco (padrão: ~/.local/share/hrpg/hrpg.db)\n  \
             MEDIA_DIR      imagens enviadas (padrão: <dados>/media)\n  \
             BIND_ADDR      endereço de escuta (padrão: 127.0.0.1:8790)\n  \
             APP_TOKEN      exige Bearer token em /api/v1\n  \
             HRPG_NO_OPEN   1 = não abre o navegador no boot\n\
             {}\
             Documentação: README.md",
            versao(),
            if cfg!(feature = "janela") {
                "[--janela] [--url <URL>] [--version|--help]"
            } else {
                "[--version|--help]"
            },
            if cfg!(feature = "janela") {
                "--janela       abre a janela própria em vez do navegador\n\
                 --url <URL>    carrega a janela em outro servidor (implica --janela)\n\n"
            } else {
                ""
            },
            if cfg!(feature = "janela") {
                "  HRPG_JANELA    1 = mesmo que --janela\n  \
                 HRPG_URL       URL de outro servidor para a janela (com --janela)\n\n"
            } else {
                "\n"
            },
        )),
        _ => None,
    }
}

/// Quem consome o endereço do servidor quando ele está de pé.
enum Abertura {
    /// Comportamento histórico: abre o navegador padrão.
    Navegador,
    /// Modo janela: entrega a URL ao laço de eventos da janela, que roda na
    /// main thread.
    #[cfg_attr(not(feature = "janela"), allow(dead_code))]
    Janela(std::sync::mpsc::Sender<String>),
}

impl Abertura {
    fn abrir(&self, url: &str) {
        match self {
            Abertura::Navegador => abrir_navegador(url),
            Abertura::Janela(envio) => {
                // Receptor perdido é janela já fechada: não há o que abrir.
                let _ = envio.send(url.to_string());
            }
        }
    }
}

fn main() -> anyhow::Result<()> {
    // `--version`/`--help` antes de tudo: quem baixou o binário precisa saber o
    // que tem na mão sem subir servidor.
    if let Some(saida) = argumento_de_linha_de_comando() {
        println!("{saida}");
        return Ok(());
    }

    // Carrega .env (se existir) antes de ler o ambiente.
    dotenvy::dotenv().ok();
    init_tracing();

    let config = Config::from_env()?;

    // Com a janela, o laço de eventos do sistema precisa da main thread: ela
    // fica com a janela e o servidor vai para uma thread própria.
    if pede_janela() {
        return com_janela(config, url_remota()?);
    }

    runtime().block_on(servidor(config, Abertura::Navegador))
}

/// Runtime tokio próprio em vez de `#[tokio::main]`: a main thread fica livre
/// para o laço de eventos da janela quando ela é pedida.
fn runtime() -> tokio::runtime::Runtime {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .expect("runtime tokio")
}

/// `--janela` (ou `HRPG_JANELA=1`) pede janela própria em vez de navegador.
/// `--url` implica a janela: é o modo de abrir o app contra outro servidor.
fn pede_janela() -> bool {
    let por_argumento = std::env::args()
        .skip(1)
        .any(|arg| arg == "--janela" || arg == "--url" || arg.starts_with("--url="));
    let por_ambiente = std::env::var("HRPG_JANELA")
        .is_ok_and(|valor| !valor.trim().is_empty() && valor.trim() != "0");
    por_argumento || por_ambiente
}

/// URL de outro servidor para a janela (`--url <URL>` ou `HRPG_URL`). `None` =
/// a janela usa o servidor local (o do processo ou o que já estiver na porta).
/// `HRPG_URL` sozinha não abre a janela: um `.env` com ela não pode fazer o
/// serviço do systemd tentar abrir janela sem sessão gráfica.
fn url_remota() -> anyhow::Result<Option<String>> {
    let mut argumentos = std::env::args().skip(1);
    while let Some(arg) = argumentos.next() {
        if arg == "--url" {
            let url = argumentos.next().context(
                "--url precisa de um endereço (ex.: --url https://minha-maquina.ts.net:8443)",
            )?;
            return Ok(Some(url));
        } else if let Some(url) = arg.strip_prefix("--url=") {
            if !url.is_empty() {
                return Ok(Some(url.to_string()));
            }
            anyhow::bail!(
                "--url= precisa de um endereço (ex.: --url=https://minha-maquina.ts.net:8443)"
            );
        }
    }
    Ok(std::env::var("HRPG_URL")
        .ok()
        .map(|url| url.trim().to_string())
        .filter(|url| !url.is_empty()))
}

#[cfg(feature = "janela")]
fn com_janela(config: Config, url: Option<String>) -> anyhow::Result<()> {
    janela::rodar(config, url)
}

#[cfg(not(feature = "janela"))]
fn com_janela(_config: Config, _url: Option<String>) -> anyhow::Result<()> {
    anyhow::bail!(
        "esta build não tem a janela própria: rode sem --janela para abrir no \
         navegador, ou compile com `cargo build -p hrpg-server --features \
         embed,janela` (no Linux, dentro de `nix-shell`)"
    )
}

async fn servidor(config: Config, abertura: Abertura) -> anyhow::Result<()> {
    // O bind vem antes de tocar no banco: o atalho do menu com o serviço já no
    // ar cai aqui, e a segunda instância não pode rodar migração nem backup em
    // cima do banco vivo.
    let listener = match tokio::net::TcpListener::bind(&config.bind_addr).await {
        Ok(listener) => listener,
        Err(erro) if erro.kind() == std::io::ErrorKind::AddrInUse => {
            let local = config.bind_addr.replace("0.0.0.0", "127.0.0.1");
            tracing::info!("já existe um servidor em http://{local}");
            if !config.auth_enabled() {
                abertura.abrir(&format!("http://{local}"));
            }
            return Ok(());
        }
        Err(erro) => {
            return Err(erro).with_context(|| format!("falha ao escutar em {}", config.bind_addr))
        }
    };

    // SQLite é um arquivo. `create_if_missing` deixa o primeiro run criar o
    // banco vazio (as migrações fazem o resto) e o WAL evita leitura travada
    // durante uma escrita.
    let options = SqliteConnectOptions::new()
        .filename(config.database_url.trim_start_matches("sqlite:"))
        .create_if_missing(true)
        .journal_mode(sqlx::sqlite::SqliteJournalMode::Wal)
        .foreign_keys(true)
        // Duas instâncias no mesmo arquivo disputam o escritor: esperar em vez
        // de falhar na primeira tentativa.
        .busy_timeout(std::time::Duration::from_secs(5));

    let pool = SqlitePoolOptions::new()
        .max_connections(5)
        .connect_with(options)
        .await
        .with_context(|| format!("falha ao abrir o banco {}", config.database_url))?;

    // Banco e build no log desde a primeira linha: rodar um binário de debug
    // contra o banco de produção é o acidente que já custou caro aqui.
    let database = database_name(&config.database_url);
    tracing::info!(
        "banco: {database} · {} · porta {}",
        if cfg!(debug_assertions) { "build de debug" } else { "release" },
        config.bind_addr
    );
    if cfg!(debug_assertions) && config.bind_addr.ends_with(":8790") {
        tracing::warn!(
            "build de DEBUG na porta padrão (8790): pare o serviço `hrpg-server` \
             antes, ou use BIND_ADDR=127.0.0.1:8791"
        );
    }

    sqlx::migrate!("./migrations")
        .run(&pool)
        .await
        .context("falha ao aplicar migrações")?;

    bootstrap::garantir_singletons(&pool)
        .await
        .context("falha ao criar os projetos internos")?;

    seed::aplicar_se_preciso(&pool)
        .await
        .context("falha ao carregar o catálogo embutido")?;

    if config.auth_enabled() {
        tracing::info!("guard de token habilitado para /api/v1");
    } else {
        tracing::warn!("APP_TOKEN não definido — /api/v1 está sem proteção por token");
    }

    #[cfg(feature = "embed")]
    tracing::info!("SPA embutida no binário");
    #[cfg(not(feature = "embed"))]
    match &config.static_dir {
        Some(dir) => tracing::info!("servindo SPA de {}", dir.display()),
        None => tracing::warn!(
            "SPA não encontrada; rode `npm run build` em web/ para servi-la pelo servidor"
        ),
    }

    // Canal de eventos para o WebSocket. Mantemos um receptor vivo para que os
    // `send` sempre tenham ao menos um destinatário.
    let (events, _keep_alive) = broadcast::channel(256);

    // Backup diário do arquivo do banco (VACUUM INTO), no próprio binário: o
    // mesmo caminho serve Linux e Windows, sem systemd nem Agendador de Tarefas.
    if let Some(dir) = config.backup_dir.clone() {
        backup::agendar(pool.clone(), dir, config.backup_keep);
    }

    let state = AppState {
        pool,
        config: Arc::new(config.clone()),
        events,
    };

    let app = routes::router(state);

    let local = listener.local_addr()?;
    tracing::info!("{NOME}-server ouvindo em http://{local}");

    // Modo local (sem `APP_TOKEN`, escutando em loopback): abre o navegador (ou
    // a janela). `HRPG_NO_OPEN=1` desliga, para quem sobe o servidor como
    // serviço.
    if !config.auth_enabled() && local.ip().is_loopback() {
        abertura.abrir(&format!("http://{local}"));
    }

    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown_signal())
        .await
        .context("servidor parou")?;

    Ok(())
}

/// Abre a URL no navegador padrão do sistema, sem bloquear. Falha em silêncio:
/// num servidor sem sessão gráfica não há o que abrir.
fn abrir_navegador(url: &str) {
    if std::env::var("HRPG_NO_OPEN").is_ok() {
        return;
    }
    let (programa, args): (&str, Vec<&str>) = if cfg!(target_os = "macos") {
        ("open", vec![url])
    } else if cfg!(target_os = "windows") {
        ("cmd", vec!["/C", "start", "", url])
    } else {
        ("xdg-open", vec![url])
    };
    let _ = std::process::Command::new(programa)
        .args(args)
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn();
}

/// Resolve em Ctrl-C (SIGINT) ou SIGTERM — este último é o usado pelo systemd.
async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };

    #[cfg(unix)]
    let terminate = async {
        match tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()) {
            Ok(mut signal) => {
                signal.recv().await;
            }
            Err(_) => std::future::pending::<()>().await,
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {}
        _ = terminate => {}
    }

    tracing::info!("sinal recebido, encerrando…");
}

fn init_tracing() {
    let filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new("hrpg_server=debug,tower_http=debug,info"));

    tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_target(false)
        .init();
}

/// Nome do banco a partir da URL (`postgres://user@host/db?host=...`), só para
/// o log. Devolve o que estiver depois da última `/` do caminho.
/// Caminho do arquivo SQLite, para o log de boot.
fn database_name(url: &str) -> String {
    url.split('?')
        .next()
        .unwrap_or(url)
        .trim_start_matches("sqlite:")
        .trim()
        .to_string()
}
