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
  import CategoryManager from './core/components/CategoryManager.svelte';
  import Settings from './core/components/Settings.svelte';
  import Shortcuts from './core/components/Shortcuts.svelte';
  import UndoToast from './core/components/UndoToast.svelte';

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
    !!store.selectedProject && !store.showJournal && !store.showCanvas,
  );

  /** A Mesa usa a altura toda (grade de fichas com rolagem própria). */
  const mesaView = $derived(store.showMesa);

  onMount(() => {
    store.initialize();
  });

  // Aplica as preferências de exibição (fonte, tamanhos, balões) globalmente.
  $effect(() => {
    const root = document.documentElement;
    root.style.setProperty('--font-app', fontStack(store.fontFamily));
    applyPreferences(root, {
      boardCardSize: store.boardCardSize,
      agendaCardSize: store.agendaCardSize,
      badgeStyle: store.badgeStyle,
      badgeRadius: store.badgeRadius,
      categoryStyle: store.categoryStyle,
      categoryRadius: store.categoryRadius,
      fontSize: store.fontSize,
      fontWeight: store.fontWeight,
      sectionWidth: store.sectionWidth,
      sectionColumnGap: store.sectionColumnGap,
      sectionSurface: store.sectionSurface,
      sidebarWidth: store.sidebarWidth,
      sidebarSurface: store.sidebarSurface,
      calendarDensity: store.calendarDensity,
      calendarShowWeekends: store.calendarShowWeekends,
      theme: store.theme,
      accentColor: store.accentColor,
    });
  });

  // Persiste as preferências no localStorage sempre que alguma mudar.
  $effect(() => {
    void store.fontFamily;
    void store.fontSize;
    void store.fontWeight;
    void store.showProjectOnAgenda;
    void store.boardCardSize;
    void store.agendaCardSize;
    void store.badgeStyle;
    void store.badgeRadius;
    void store.categoryStyle;
    void store.categoryRadius;
    void store.badgeIcon;
    void store.sectionWidth;
    void store.sectionColumnGap;
    void store.sectionSurface;
    void store.sidebarWidth;
    void store.sidebarSurface;
    void store.calendarDensity;
    void store.calendarShowWeekends;
    void store.calendarHideCompletedByDefault;
    void store.calendarViewMode;
    void store.viewSwitchStyle;
    void store.theme;
    void store.accentColor;
    void store.combatLayout;
    store.savePreferences();
  });
</script>

<div class="app">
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
    {:else if store.selectedProject}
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
<CategoryManager />
<Settings />
<Shortcuts />
<UndoToast />

<style>
  .app {
    display: grid;
    grid-template-columns: var(--sidebar-width, 240px) 1fr;
    height: 100%;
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
