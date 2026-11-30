<script lang="ts">
  import { store } from '../store.svelte.js';
  import Icon from './Icon.svelte';
  import Portrait from './Portrait.svelte';
  import type { Card } from '../types';
  import { attitudeLabel, npcIdentityLine, statusLabel } from '../npc.js';

  let { task, draggable = true, sheetInline = false }: {
    task: Card;
    /** Desabilita arrastar (ex.: cards da Mesa, que não têm ordem). */
    draggable?: boolean;
    /** Abre a ficha do NPC maximizada na lista, em vez de numa modal. */
    sheetInline?: boolean;
  } = $props();

  let dragOver = $state(false);
  /** Onde o card solto entra em relação a este: acima ou abaixo. */
  let dropPlace = $state<'before' | 'after'>('before');
  let cardEl = $state<HTMLElement | null>(null);

  // Menu de contexto (botão direito).
  let menuOpen = $state(false);
  let menuLeft = $state(0);
  let menuTop = $state(0);

  const project = $derived(store.campaigns.find((p) => p.id === task.campaign_id) ?? null);
  /** Cor do projeto (definida pelo usuário), usada para diferenciar os cards. */
  const projectColor = $derived(project?.color ?? 'var(--accent)');
  /** Encontro de combate: mostra o resumo dos monstros e o local na lista. */
  const encounter = $derived(store.isEncounter(task));
  /** Local e região do encontro (o local é um card de "Locais" ou "Regiões"). */
  const place = $derived(encounter ? store.encounterPlace(task) : null);
  /** Ficha de NPC do card (vazia enquanto o card não tiver ficha). */
  const npc = $derived(store.npcSheetOf(task.id));
  /** Card da coluna NPCs: tem ficha própria, então a nota não aparece. */
  const npcCard = $derived(store.isNpcCard(task));
  /** Espécie e classe vinculadas à ficha do NPC (catálogos do PHB 2024). */
  const npcSpecies = $derived(
    npc?.species_id ? (store.species.find((item) => item.id === npc.species_id) ?? null) : null,
  );
  const npcClass = $derived(
    npc?.class_id ? (store.classes.find((item) => item.id === npc.class_id) ?? null) : null,
  );

  /**
   * Texto do card no preview do board. As notas do acervo começam pela
   * referência do livro (`Livro: Ghosts of Saltmarsh, p. 13`), que não descreve
   * o card: ela sai do preview (o texto completo fica no `title` do parágrafo).
   */
  function notesPreview(text: string): string {
    return text.replace(/^\s*Livro:[^\n]*\n+/, '').trim();
  }

  function onDragStart(event: DragEvent) {
    if (!draggable) {
      event.preventDefault();
      return;
    }
    if (event.dataTransfer) {
      event.dataTransfer.setData('text/plain', task.id);
      event.dataTransfer.effectAllowed = 'move';
    }
  }

  function onDragOver(event: DragEvent) {
    event.preventDefault();
    event.stopPropagation();
    const rect = (event.currentTarget as HTMLElement).getBoundingClientRect();
    // Metade superior = insere antes; inferior = insere depois.
    dropPlace = event.clientY < rect.top + rect.height / 2 ? 'before' : 'after';
    dragOver = true;
  }

  function onDrop(event: DragEvent) {
    event.preventDefault();
    event.stopPropagation();
    dragOver = false;
    const draggedId = event.dataTransfer?.getData('text/plain');
    if (!draggedId || draggedId === task.id) return;

    store.moveTaskRelative(draggedId, task.section_id, task.id, dropPlace);
  }

  // --- Menu de contexto (botão direito) --------------------------------------

  /** Dimensões aproximadas do menu, para mantê-lo dentro da viewport. */
  const MENU_WIDTH = 168;
  const MENU_HEIGHT = 96;

  function openMenu(event: MouseEvent) {
    event.preventDefault();
    event.stopPropagation();
    store.selectTask(task.id);
    menuLeft = Math.max(8, Math.min(event.clientX, window.innerWidth - MENU_WIDTH - 8));
    menuTop = Math.max(8, Math.min(event.clientY, window.innerHeight - MENU_HEIGHT - 8));
    menuOpen = true;
  }

  function closeMenu() {
    menuOpen = false;
  }

  function menuEdit() {
    closeMenu();
    store.openTask(task.id);
  }

  function menuDelete() {
    closeMenu();
    void store.deleteCard(task.id);
  }

  // Fecha o menu ao apertar Esc, rolar a página ou redimensionar a janela.
  $effect(() => {
    if (!menuOpen) return;
    const close = () => (menuOpen = false);
    const onEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') close();
    };
    window.addEventListener('keydown', onEscape);
    window.addEventListener('scroll', close, true);
    window.addEventListener('resize', close);
    return () => {
      window.removeEventListener('keydown', onEscape);
      window.removeEventListener('scroll', close, true);
      window.removeEventListener('resize', close);
    };
  });

  // Mantém o card selecionado visível ao navegar por teclado.
  let wasSelected = false;
  $effect(() => {
    const selected = store.selectedTaskId === task.id;
    if (selected && !wasSelected) {
      cardEl?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    }
    wasSelected = selected;
  });
</script>

<!-- O card é um contêiner com elementos interativos aninhados; a seleção por clique
     é um extra e toda a operação por teclado é tratada globalmente em Shortcuts. -->
<!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
<article
  class="card"
  class:completed={task.completed}
  class:npc-dead={npc?.status === 'dead'}
  class:dragover={dragOver}
  class:drop-before={dragOver && dropPlace === 'before'}
  class:drop-after={dragOver && dropPlace === 'after'}
  class:selected={store.selectedTaskId === task.id ||
    (store.showMesa && store.mesaActiveId === task.id)}
  data-task-id={task.id}
  data-mesa-item={store.showMesa ? task.id : undefined}
  bind:this={cardEl}
  draggable={draggable}
  ondragstart={onDragStart}
  ondragover={onDragOver}
  ondragleave={() => (dragOver = false)}
  ondrop={onDrop}
  onclick={() => store.selectTask(task.id)}
  ondblclick={() => store.openTask(task.id, sheetInline)}
  oncontextmenu={openMenu}
>
  <div class="top">
    <span class="title">{task.title}</span>
  </div>

  {#if encounter && (task.encounter_summary || place)}
    <div class="encounter">
      {#if task.encounter_summary}
        <p class="monsters" title={task.encounter_summary}>{task.encounter_summary}</p>
      {/if}
      {#if place}
        {@const region = place.region}
        <div class="places">
          <button
            type="button"
            class="place"
            title="Abrir o local {place.place.title}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openTask(place.place.id);
            }}
          >
            {place.place.title}
          </button>
          {#if region}
            <button
              type="button"
              class="place region"
              title="Abrir a região {region.title}"
              onclick={(event) => {
                event.stopPropagation();
                void store.openTask(region.id);
              }}
            >
              {region.title}
            </button>
          {/if}
        </div>
      {/if}
    </div>
  {/if}

  {#if npc}
    <div class="npc">
      {#if npc.portrait_url}
        <Portrait url={npc.portrait_url} name={task.title} color={npc.color} size={20} />
      {/if}
      <span
        class="npc-attitude {npc.attitude}"
        title="Atitude: {attitudeLabel(npc.attitude)}"
      ></span>
      {#if npcIdentityLine(npc)}
        <span class="npc-role" title={npcIdentityLine(npc)}>{npcIdentityLine(npc)}</span>
      {/if}
      {#if npc.status !== 'alive'}
        <span class="npc-status" title="Situação: {statusLabel(npc.status)}"
          >{statusLabel(npc.status)}</span
        >
      {/if}
    </div>
    {#if npcSpecies || npcClass || npc.faction_id}
      <div class="npc-origin">
        {#if npc.faction_id}
          <button
            type="button"
            class="npc-link faction"
            title="Abrir a facção {npc.faction_title ?? ''}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openTask(npc.faction_id!);
            }}
          >
            {npc.faction_title ?? 'Facção'}
          </button>
        {/if}
        {#if npcSpecies}
          <button
            type="button"
            class="npc-link"
            title="Abrir a espécie {npcSpecies.name}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openSpecies(npcSpecies.id);
            }}
          >
            {npcSpecies.name}
          </button>
        {/if}
        {#if npcClass}
          <button
            type="button"
            class="npc-link"
            title="Abrir a classe {npcClass.name}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openClass(npcClass.id);
            }}
          >
            {npcClass.name}{#if npc.class_level} {npc.class_level}{/if}
          </button>
        {/if}
      </div>
    {/if}
    {#if npc.summary.trim()}
      <p class="npc-summary" title={npc.summary}>{npc.summary}</p>
    {/if}
    {#if npc.place_id || npc.monster_id}
      <div class="npc-meta">
        {#if npc.place_id}
          <button
            type="button"
            class="npc-place"
            title="Abrir o local {npc.place_title ?? ''}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openTask(npc.place_id!);
            }}
          >
            <Icon name="map" size="0.95em" />{npc.place_title ?? 'Local'}
          </button>
        {/if}
        {#if npc.monster_id}
          <button
            type="button"
            class="npc-link"
            title="Abrir o stat block {npc.monster_name ?? ''}"
            onclick={(event) => {
              event.stopPropagation();
              void store.openMonster(npc.monster_id!);
            }}
          >
            {npc.monster_name ?? 'Combatente'}{#if npc.monster_cr}
              · CR {npc.monster_cr}{/if}
          </button>
        {/if}
      </div>
    {/if}
  {/if}

  {#if !npcCard && !encounter && task.notes.trim()}
    <!-- Acervo da campanha: a nota é a descrição do card (facção, local…). -->
    <p class="notes" title={task.notes}>{notesPreview(task.notes)}</p>
  {/if}
</article>

{#if menuOpen}
  <button
    class="menu-backdrop"
    aria-label="Fechar menu"
    onclick={closeMenu}
    oncontextmenu={(event) => {
      event.preventDefault();
      closeMenu();
    }}
  ></button>
  <div
    class="context-menu"
    style="left: {menuLeft}px; top: {menuTop}px"
    role="menu"
    aria-label="Ações do card"
  >
    <button role="menuitem" onclick={menuEdit}>
      <Icon name="pencil" size="1em" /> Editar
    </button>
    <button role="menuitem" class="danger" onclick={menuDelete}>
      <Icon name="trash" size="1em" /> Excluir
    </button>
  </div>
{/if}

<style>
  .card {
    position: relative;
    display: flex;
    flex-direction: column;
    gap: 0;
    padding: 8px 10px;
    font-size: var(--board-card-font, 14px);
    border: 1px solid var(--border);
    border-radius: 8px;
    background: var(--panel-2);
    cursor: grab;
  }

  .card:active {
    cursor: grabbing;
  }


  .card.dragover {
    border-color: var(--accent);
  }

  /* Linha de inserção: mostra se o card solto entra acima ou abaixo. */
  .card.drop-before::after,
  .card.drop-after::after {
    content: '';
    position: absolute;
    left: 4px;
    right: 4px;
    height: 2px;
    border-radius: 2px;
    background: var(--accent);
    pointer-events: none;
  }

  .card.drop-before::after {
    top: -1px;
  }

  .card.drop-after::after {
    bottom: -1px;
  }

  /* Borda vermelha no balão dos filhos quando a conclusão do pai é bloqueada. */


  /* Cards de vários projetos recebem a cor do projeto para diferenciar a
     qual campanha cada um pertence. */

  /* Seleção (clique ou teclado): o mesmo anel de foco do app, chapado sobre
     a borda. O `box-shadow` por fora era cortado pela rolagem da coluna. */
  .card.selected {
    outline: 2px solid var(--accent);
    outline-offset: -2px;
  }

  .card.completed .title {
    color: var(--muted);
    text-decoration: line-through;
  }

  /* NPC: atitude e identificação à vista, sem abrir a ficha. */
  .npc {
    display: flex;
    align-items: center;
    gap: 6px;
    margin-top: 4px;
    color: var(--muted);
    font-size: 11px;
  }

  .npc-attitude {
    flex: none;
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--muted);
  }

  .npc-attitude.ally {
    background: var(--ok);
  }

  .npc-attitude.friendly {
    background: var(--warn);
  }

  .npc-attitude.hostile {
    background: var(--danger);
  }

  .npc-role {
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .npc-status {
    flex: none;
    padding: 0 6px;
    border: 1px solid color-mix(in srgb, var(--danger) 45%, transparent);
    border-radius: 999px;
    color: var(--danger);
    font-size: 10px;
  }

  .npc-origin {
    display: flex;
    flex-wrap: wrap;
    gap: 4px;
    margin-top: 4px;
  }

  .npc-link {
    --btn-bg: color-mix(in srgb, var(--accent) 12%, transparent);
    --btn-bg-hover: color-mix(in srgb, var(--accent) 20%, transparent);
    --btn-border: transparent;
    --btn-fg: var(--accent);
    padding: 0 7px;
    border-radius: 999px;
    font-size: 10px;
    font-weight: 600;
  }

  .npc-summary {
    margin: 4px 2px 0;
    color: var(--muted);
    font-size: 11px;
    line-height: 1.45;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    white-space: normal;
  }

  /* Local e combatente: o que o mestre precisa ter à mão sem abrir a ficha. */
  .npc-meta {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 6px;
    margin-top: 4px;
    color: var(--muted);
    font-size: 10px;
  }

  .npc-place {
    --btn-bg: transparent;
    --btn-bg-hover: color-mix(in srgb, var(--muted) 16%, transparent);
    --btn-fg: var(--muted);
    --btn-border: transparent;
    --btn-border-hover: transparent;
    display: inline-flex;
    align-items: center;
    gap: 3px;
    min-width: 0;
    padding: 0 4px 0 0;
    border-radius: 4px;
    overflow: hidden;
    white-space: nowrap;
    text-overflow: ellipsis;
  }

  /* Chip da facção: mesma pílula da espécie e da classe, em cor de destaque. */
  .npc-link.faction {
    --btn-bg: color-mix(in srgb, var(--warning, var(--accent)) 14%, transparent);
    --btn-bg-hover: color-mix(in srgb, var(--warning, var(--accent)) 24%, transparent);
    --btn-fg: var(--warning, var(--accent));
  }

  /* NPC morto: mesmo traço do card concluído, sem mexer no `completed`. */
  .card.npc-dead .title {
    color: var(--muted);
    text-decoration: line-through;
  }

  .notes {
    margin: 6px 2px 2px;
    color: var(--muted);
    font-size: 11px;
    line-height: 1.45;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    white-space: normal;
  }

  .top {
    display: flex;
    align-items: flex-start;
    gap: 8px;
  }

  /* Encontro: resumo dos monstros e o local à vista, sem abrir o card. */
  .encounter {
    display: flex;
    flex-direction: column;
    gap: 3px;
    margin-top: 4px;
    color: var(--muted);
    font-size: 11px;
  }

  /* Resumo dos monstros ("3x Goblin, 1x Ogre"): no máximo duas linhas. */
  .encounter .monsters {
    display: -webkit-box;
    -webkit-box-orient: vertical;
    -webkit-line-clamp: 2;
    line-clamp: 2;
    margin: 0;
    color: var(--text);
    overflow: hidden;
  }

  .encounter .places {
    display: flex;
    flex-wrap: wrap;
    gap: 4px;
  }

  .encounter .place {
    max-width: 100%;
    padding: 0 7px;
    border: 1px solid var(--border);
    border-radius: 999px;
    background: transparent;
    color: var(--muted);
    font-size: 10px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .encounter .place:hover {
    border-color: var(--accent);
    color: var(--accent);
  }

  /* A região fica depois do local, com peso menor: é o contexto dele. */
  .encounter .place.region {
    border-style: dashed;
    font-style: italic;
  }

  .title {
    flex: 1;
    word-break: break-word;
  }

  /* Categorias ao lado direito do título, em tamanho menor. O visual de cada
     chip (estilo/raio) é global e configurável em `app.css`/Configurações. */



  /* Balão de categorias aberto pelo menu de contexto. */













  /* Balões ao lado do título: mesma linha, encostados à direita. Limitamos a
     largura para o título não sumir e permitimos quebra em cards estreitos. */

  /* Menu de contexto (botão direito no card). */
  .menu-backdrop {
    position: fixed;
    inset: 0;
    z-index: 1090;
    padding: 0;
    border: none;
    border-radius: 0;
    background: transparent;
    cursor: default;
  }

  .menu-backdrop:hover {
    border: none;
  }

  .context-menu {
    position: fixed;
    z-index: 1100;
    min-width: 168px;
    display: flex;
    flex-direction: column;
    padding: 4px;
    border: 1px solid var(--border);
    border-radius: 10px;
    background: var(--panel);
    box-shadow: 0 12px 40px rgba(0, 0, 0, 0.5);
  }

  .context-menu button {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    padding: 7px 9px;
    background: transparent;
    border: none;
    border-radius: 7px;
    text-align: left;
  }

  .context-menu button:hover,
  .context-menu button:focus {
    background: var(--panel-2);
    border: none;
  }

  .context-menu button.danger {
    color: var(--danger);
  }







  /* Hover e foco trocam o fundo; o anel de foco é o padrão do app
     (`button:focus-visible` em app.css), inclusive na navegação j/k. */







</style>
