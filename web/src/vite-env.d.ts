/**
 * Ponte da janela própria (`hrpg-server --janela`), injetada pelo servidor
 * antes de a página carregar (ver `PONTE_JS` em `server/src/janela.rs`). Só
 * existe dentro da janela: no navegador `window.hrpg` é `undefined`.
 */
interface HrpgJanela {
  /** Arrasta a janela (a janela não tem barra do sistema). */
  mover(): void;
  /** Maximiza ou restaura. */
  maximizar(): void;
  /** Redimensiona pela borda indicada. */
  redimensionar(direcao: 'n' | 's' | 'e' | 'w' | 'ne' | 'nw' | 'se' | 'sw'): void;
}

interface Window {
  hrpg?: HrpgJanela;
}
