// Vertical do RPG (perfil `dnd`).
//
// Na fase 2 este pacote passa a exportar as views e componentes que hoje
// vivem em `frontend/src/lib/` (CharacterModal, NpcSheet, Mesa, CombatPanel,
// Bestiary, representações do acervo, sheet/*, dnd.ts, classes.ts, ...).
//
// O kangen (@kangen/core) continua dono do store, do cliente HTTP, dos tipos
// de núcleo e dos primitivos de UI; este pacote consome esses exports.

export const RPG_MODULE_VERSION = '0.1.0';
