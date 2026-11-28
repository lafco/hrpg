<script lang="ts">
  import { store } from '../store.svelte.js';
  import { autofocus, composerKeys } from '../actions';
  import Icon from './Icon.svelte';
  import ProjectContextMenu from './ProjectContextMenu.svelte';
  import type { Campaign } from '../types';

  let adding = $state(false);
  let name = $state('');
  /** Projeto e posição do menu de contexto (botão direito na lista). */
  let projectMenu = $state<{ project: Campaign; x: number; y: number } | null>(null);

  let addingCanvas = $state(false);
  let canvasName = $state('');

  /**
   * As campanhas: os projetos internos (Notas e o acervo da Mesa) têm abas
   * próprias e não entram na lista.
   */
  const campaigns = $derived(
    store.visibleCampaigns.filter((p) => !p.is_notes && !p.is_mesa),
  );

  async function submit(event: SubmitEvent) {
    event.preventDefault();
    const value = name.trim();
    if (!value) return;
    await store.createCampaign(value);
    name = '';
    adding = false;
  }

  function cancel() {
    adding = false;
    name = '';
  }

  function openProjectMenu(event: MouseEvent, project: Campaign) {
    event.preventDefault();
    event.stopPropagation();
    projectMenu = { project, x: event.clientX, y: event.clientY };
  }

  async function submitCanvas(event: SubmitEvent) {
    event.preventDefault();
    const value = canvasName.trim();
    if (!value) return;
    await store.createCanvas(value);
    canvasName = '';
    addingCanvas = false;
  }

  function cancelCanvas() {
    addingCanvas = false;
    canvasName = '';
  }

  function removeCanvas(canvas: { id: string; name: string }) {
    // Sem confirmação: a remoção entra na janela de desfazer (UndoToast).
    void store.deleteCanvas(canvas.id);
  }
</script>

<aside class="sidebar">
  <div class="scroll">
    <nav>
      <button
        class="item"
        class:active={store.showJournal}
        onclick={() => void store.openNotes()}
      >
        <Icon name="notes" size="1.05em" />
        <span>Notas</span>
      </button>

      <button
        class="item"
        class:active={store.showMesa}
        onclick={() => void store.openMesa()}
      >
        <Icon name="shield" size="1.05em" />
        <span>Mesa</span>
      </button>

      <button
        class="item"
        class:active={store.showCanvas}
        onclick={() => void store.openCanvas()}
      >
        <Icon name="map" size="1.05em" />
        <span>Canvas</span>
      </button>

      <div class="sep"></div>

      {#each campaigns as project (project.id)}
        <div
          class="project-row"
          class:active={!store.showGlobalCalendar &&
            !store.showJournal &&
            project.id === store.activeCampaignId}
          role="group"
          aria-label={project.name}
          oncontextmenu={(event) => openProjectMenu(event, project)}
        >
          <input
            type="color"
            class="swatch"
            value={project.color}
            title="Cor do projeto"
            aria-label="Cor do projeto {project.name}"
            onchange={(event) =>
              store.updateCampaign(project.id, { color: event.currentTarget.value })}
          />
          <button
            class="item"
            onclick={() => {
              store.showGlobalCalendar = false;
              store.showJournal = false;
              store.showCanvas = false;
              store.showMesa = false;
              store.openCampaign(project.id);
            }}
          >
            {project.name}
          </button>
        </div>
      {:else}
        <p class="empty">Nenhum projeto</p>
      {/each}
    </nav>

    {#if adding}
      <form onsubmit={submit}>
        <input
          bind:value={name}
          placeholder="Nome da campanha"
          use:autofocus
          use:composerKeys={cancel}
        />
        <div class="row">
          <button type="submit" class="primary">Criar</button>
          <button type="button" class="ghost" onclick={cancel}>Cancelar</button>
        </div>
      </form>
    {:else}
      <button class="ghost add" onclick={() => (adding = true)}>
        + Nova campanha
      </button>
    {/if}

    <div class="sep"></div>

    <div class="head">Canvas</div>
    {#each store.visibleCanvases as canvas (canvas.id)}
      <div
        class="project-row"
        class:active={store.showCanvas && canvas.id === store.selectedCanvasId}
      >
        <button class="item" onclick={() => void store.openCanvas(canvas.id)}>{canvas.name}</button>
        <button
          class="ghost mini"
          title="Remover canvas"
          aria-label="Remover canvas {canvas.name}"
          onclick={() => removeCanvas(canvas)}
        >
          <Icon name="trash" size="0.9em" />
        </button>
      </div>
    {:else}
      <p class="empty">Nenhum mapa</p>
    {/each}

    {#if addingCanvas}
      <form onsubmit={submitCanvas}>
        <input
          bind:value={canvasName}
          placeholder="Nome do canvas"
          use:autofocus
          use:composerKeys={cancelCanvas}
        />
        <div class="row">
          <button type="submit" class="primary">Criar</button>
          <button type="button" class="ghost" onclick={cancelCanvas}>Cancelar</button>
        </div>
      </form>
    {:else}
      <button class="ghost add" onclick={() => (addingCanvas = true)}>+ Novo canvas</button>
    {/if}
  </div>

  <div class="footer">
    <div class="footer-actions">
      <button
        class="ghost icon-btn"
        title="Atalhos de teclado (?)"
        aria-label="Atalhos de teclado"
        onclick={() => (store.helpOpen = true)}
      >
        <Icon name="keyboard" size="1em" />
      </button>
      <button
        class="ghost icon-btn"
        title="Configurações"
        aria-label="Configurações"
        onclick={() => (store.settingsOpen = true)}
      >
        <Icon name="gear" size="1em" />
      </button>
    </div>
  </div>
</aside>

{#if projectMenu}
  <ProjectContextMenu
    project={projectMenu.project}
    x={projectMenu.x}
    y={projectMenu.y}
    onclose={() => (projectMenu = null)}
  />
{/if}

<style>
  .sidebar {
    display: flex;
    flex-direction: column;
    gap: 12px;
    min-height: 0;
    padding: var(--sidebar-pad, 16px 12px);
    border-right: 1px solid var(--sidebar-border, var(--border));
    background: var(--sidebar-surface, var(--panel));
    overflow: hidden;
  }

  /* Conteúdo rolável; o rodapé abaixo fica sempre visível dentro da sidebar. */
  .scroll {
    display: flex;
    flex-direction: column;
    flex: 1;
    min-height: 0;
    gap: 12px;
    overflow-y: auto;
  }

  .footer {
    display: flex;
    flex: 0 0 auto;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding-top: 6px;
  }

  .footer-actions {
    display: flex;
    gap: 4px;
  }

  .icon-btn {
    display: inline-flex;
    align-items: center;
    padding: 5px 7px;
    font-size: 16px;
    line-height: 1;
  }

  nav {
    display: flex;
    flex-direction: column;
    gap: 2px;
  }

  .item {
    text-align: left;
    background: transparent;
    border-color: transparent;
    padding: 8px 10px;
    border-radius: 8px;
  }



  .item.active {
    background: var(--panel-2);
    border-color: var(--border);
  }

  .project-row {
    display: flex;
    align-items: center;
    gap: 2px;
    border: 1px solid transparent;
    border-radius: 8px;
  }

  .project-row:hover {
    background: var(--panel-2);
  }

  .project-row.active {
    background: var(--panel-2);
    border-color: var(--border);
  }

  .project-row .item {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  /* Pequeno quadrado de cor que abre o seletor nativo ao clicar. */
  .swatch {
    flex: 0 0 auto;
    width: 16px;
    height: 16px;
    min-width: 16px;
    padding: 0;
    margin-left: 6px;
    border: 1px solid var(--border);
    border-radius: 5px;
    background: transparent;
    cursor: pointer;
    -webkit-appearance: none;
    appearance: none;
    overflow: hidden;
  }

  .swatch::-webkit-color-swatch-wrapper {
    padding: 0;
  }

  .swatch::-webkit-color-swatch {
    border: none;
    border-radius: 3px;
  }

  .swatch::-moz-color-swatch {
    border: none;
    border-radius: 3px;
  }

  .sep {
    height: 1px;
    margin: 4px 2px;
    background: var(--border);
  }

  .add {
    text-align: left;
  }

  .head {
    padding: 2px 10px 4px;
    color: var(--muted);
    font-size: 12px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
  }

  .mini {
    flex: 0 0 auto;
    padding: 4px 6px;
    margin-right: 4px;
    line-height: 1;
    opacity: 0;
  }

  .project-row:hover .mini,
  .project-row.active .mini {
    opacity: 1;
  }

  .empty {
    color: var(--muted);
    padding: 4px 10px;
  }

  .row {
    display: flex;
    gap: 6px;
    margin-top: 6px;
  }
</style>
