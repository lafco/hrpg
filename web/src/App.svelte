<script lang="ts">
  import { onMount } from 'svelte';
  import { store } from './core/store.svelte.js';
  import { fontStack } from './core/fonts';
  import { applyPreferences } from './core/preferences';
  import Sidebar from './core/components/Sidebar.svelte';
  import Board from './core/components/Board.svelte';
  import Journal from './core/components/Journal.svelte';
  import Canvas from './core/components/Canvas.svelte';
  import Mesa from '@hrpg/web/components/Mesa.svelte';
  import TaskModal from './core/components/TaskModal.svelte';
  import MonsterModal from '@hrpg/web/components/MonsterModal.svelte';
  import SpellModal from '@hrpg/web/components/SpellModal.svelte';
  import ClassModal from '@hrpg/web/components/ClassModal.svelte';
  import SpeciesModal from '@hrpg/web/components/SpeciesModal.svelte';
  import BackgroundModal from '@hrpg/web/components/BackgroundModal.svelte';
  import FeatModal from '@hrpg/web/components/FeatModal.svelte';
  import ItemModal from '@hrpg/web/components/ItemModal.svelte';
  import NpcSheet from '@hrpg/web/components/NpcSheet.svelte';
  import CombatPanel from '@hrpg/web/components/CombatPanel.svelte';
  import Settings from './core/components/Settings.svelte';
  import Shortcuts from './core/components/Shortcuts.svelte';
  import UndoToast from './core/components/UndoToast.svelte';

  /**
   * Janela própria (`hrpg-server --janela`): ela não tem a barra do sistema.
   * Quem sinaliza isso é a ponte `window.hrpg`, injetada pelo servidor antes de
   * a página carregar — no navegador ela não existe. Com ela, um grip fino no
   * topo arrasta a janela e as bordas redimensionam.
   */
  let janela = $state(typeof window !== 'undefined' && !!window.hrpg);

  /** Largura da zona (invisível) do grip, altura dela e faixa de borda. */
  const GRIP_LARGURA = 120;
  const GRIP_ALTURA = 16;
  const BORDA = 6;

  type Direcao = 'n' | 's' | 'e' | 'w' | 'ne' | 'nw' | 'se' | 'sw';

  /** Direção de redimensionamento quando o ponteiro está numa das bordas. */
  function direcaoDaBorda(x: number, y: number): Direcao | null {
    let direcao = '';
    if (y <= BORDA) direcao += 'n';
    else if (y >= window.innerHeight - BORDA) direcao += 's';
    if (x <= BORDA) direcao += 'w';
    else if (x >= window.innerWidth - BORDA) direcao += 'e';
    return (direcao || null) as Direcao | null;
  }

  /** O ponteiro está na faixa do grip: topo da janela, centro da largura. */
  function naFaixaDoGrip(e: MouseEvent): boolean {
    return (
      e.clientY <= GRIP_ALTURA && Math.abs(e.clientX - window.innerWidth / 2) <= GRIP_LARGURA / 2
    );
  }

  /** Controles do conteúdo não podem perder o clique para o arraste. */
  const INTERATIVO = 'button, input, select, textarea, a, label, [role="button"]';

  function aoPressionar(e: MouseEvent) {
    const ponte = window.hrpg;
    if (!ponte || e.button !== 0) return;

    const alvo = e.target instanceof Element ? e.target : null;
    if (naFaixaDoGrip(e) && !alvo?.closest(INTERATIVO)) {
      e.preventDefault();
      e.stopPropagation();
      // Duplo clique no grip maximiza, como na barra do sistema faria.
      if (e.detail >= 2) ponte.maximizar();
      else ponte.mover();
      return;
    }

    const direcao = direcaoDaBorda(e.clientX, e.clientY);
    if (direcao) {
      e.preventDefault();
      e.stopPropagation();
      ponte.redimensionar(direcao);
    }
  }

  const CURSOES: Record<Direcao, string> = {
    n: 'ns-resize',
    s: 'ns-resize',
    e: 'ew-resize',
    w: 'ew-resize',
    ne: 'nesw-resize',
    sw: 'nesw-resize',
    nw: 'nwse-resize',
    se: 'nwse-resize',
  };

  /** Cursor de borda/grip: sem ele ninguém descobre que a janela se move. */
  function aoMoverMouse(e: MouseEvent) {
    const direcao = direcaoDaBorda(e.clientX, e.clientY);
    document.body.style.cursor = direcao
      ? CURSOES[direcao]
      : naFaixaDoGrip(e)
        ? 'grab'
        : '';
  }

  /** Liga o arraste e o redimensionamento; devolve o desligamento. */
  function ligarJanela(): () => void {
    // Captura antes do conteúdo: arrastar não pode virar clique na página.
    window.addEventListener('mousedown', aoPressionar, true);
    window.addEventListener('mousemove', aoMoverMouse);
    return () => {
      window.removeEventListener('mousedown', aoPressionar, true);
      window.removeEventListener('mousemove', aoMoverMouse);
      document.body.style.cursor = '';
    };
  }

  /**
   * A campanha abre sempre no board: é o acervo dela (encontros, NPCs, fichas).
   * Não existe Agenda neste app.
   */
  const projectBoard = $derived(true);

  /**
   * No board a página não rola: a área das seções ocupa o espaço restante e
   * cada seção rola os próprios cards internamente.
   */
  const boardView = $derived(
    !!store.activeCampaign && !store.showJournal && !store.showCanvas,
  );

  /** A Mesa usa a altura toda (grade de fichas com rolagem própria). */
  const mesaView = $derived(store.showMesa);

  onMount(() => {
    store.initialize();
    if (!janela) return;
    return ligarJanela();
  });

  // Aplica as preferências de exibição (fonte, tamanhos, balões) globalmente.
  $effect(() => {
    const root = document.documentElement;
    root.style.setProperty('--font-app', fontStack(store.fontFamily));
    applyPreferences(root, {
      boardCardSize: store.boardCardSize,
      fontSize: store.fontSize,
      fontWeight: store.fontWeight,
      sectionWidth: store.sectionWidth,
      sectionColumnGap: store.sectionColumnGap,
      sectionSurface: store.sectionSurface,
      sidebarWidth: store.sidebarWidth,
      sidebarSurface: store.sidebarSurface,
      theme: store.theme,
      accentColor: store.accentColor,
    });
  });

  // Persiste as preferências no localStorage sempre que alguma mudar.
  $effect(() => {
    void store.fontFamily;
    void store.fontSize;
    void store.fontWeight;
    void store.boardCardSize;
    void store.sectionWidth;
    void store.sectionColumnGap;
    void store.sectionSurface;
    void store.sidebarWidth;
    void store.sidebarSurface;
    void store.theme;
    void store.accentColor;
    void store.combatLayout;
    store.savePreferences();
  });
</script>

<div class="app">
  {#if janela}
    <!-- Grip da janela própria: a área de arraste é maior que o desenho. -->
    <span class="janela-grip" aria-hidden="true"></span>
  {/if}
  <Sidebar />
  <main
    class="main"
    class:canvas={store.showCanvas}
    class:board-view={boardView}
    class:mesa-view={mesaView}
  >
    {#if store.error}
      <div class="banner">
        <span>{store.error}</span>
        <button class="ghost" onclick={() => (store.error = null)}>fechar</button>
      </div>
    {/if}

    {#if store.loading}
      <div class="placeholder">Carregando…</div>
    {:else if store.showJournal}
      <Journal />
    {:else if store.showCanvas}
      <Canvas />
    {:else if store.showMesa}
      <Mesa />
    {:else if store.activeCampaign}
      <Board />
    {:else}
      <div class="placeholder">Crie um projeto para começar</div>
    {/if}
  </main>
</div>

<TaskModal />
<MonsterModal />
<SpellModal />
<ClassModal />
<SpeciesModal />
<BackgroundModal />
<FeatModal />
<ItemModal />
<!-- Ficha de NPC aberta dentro da lista da Mesa é renderizada por ela; aqui
     fica só a modal, usada pelos outros pontos de acesso. -->
{#if !(store.npcSheetInline && store.showMesa)}
  <NpcSheet />
{/if}
<CombatPanel />
<Settings />
<Shortcuts />
<UndoToast />

<style>
  .app {
    display: grid;
    grid-template-columns: var(--sidebar-width, 240px) 1fr;
    height: 100%;
  }

  /* Grip da janela própria: sem a barra do sistema, esta barrinha fina no topo
     é a única marca de onde arrastar. A área que arrasta é maior (ver
     `GRIP_ALTURA`/`GRIP_LARGURA`) e fica transparente. */
  .janela-grip {
    position: fixed;
    top: 4px;
    left: 50%;
    transform: translateX(-50%);
    width: 44px;
    height: 4px;
    border-radius: 999px;
    background: var(--muted);
    opacity: 0.3;
    pointer-events: none;
    z-index: 100;
  }

  .main {
    min-width: 0;
    overflow: auto;
    padding: 16px 20px;
  }

  .main.canvas {
    overflow: hidden;
    padding: 0;
  }

  /* No board a página fica fixa; o scroll acontece só dentro das seções. */
  .main.board-view {
    display: flex;
    flex-direction: column;
    overflow: hidden;
  }

  /* A Mesa ocupa a altura toda; a grade de fichas rola internamente. */
  .main.mesa-view {
    display: flex;
    flex-direction: column;
    overflow: hidden;
  }

  .main.mesa-view :global(.mesa) {
    flex: 1;
    overflow-y: auto;
  }

  .banner {
    flex: none;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 12px;
    padding: 8px 12px;
    border: 1px solid var(--danger);
    border-radius: 8px;
    background: var(--danger-bg);
    color: var(--danger-text);
  }

  .placeholder {
    padding: 48px;
    color: var(--muted);
    text-align: center;
  }


</style>
