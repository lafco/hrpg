import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';
import { svelte } from '@sveltejs/vite-plugin-svelte';

// A SPA do RPG: o app em `src/` (App, Sidebar, telas), o núcleo em `src/core`
// (store, cliente HTTP, tipos, primitivos de UI) e as telas de RPG em `src/lib`
// (fichas, bestiário, encontros). O dev server faz proxy para o hrpg-server.
export default defineConfig({
  plugins: [svelte()],
  resolve: {
    alias: {
      '@hrpg/core': fileURLToPath(new URL('./src/core', import.meta.url)),
      '@hrpg/web': fileURLToPath(new URL('./src/lib', import.meta.url)),
    },
  },
  server: {
    port: 5174,
    proxy: {
      '/api': { target: 'http://127.0.0.1:8790', ws: true },
      '/health': { target: 'http://127.0.0.1:8790' },
      '/media': { target: 'http://127.0.0.1:8790' },
    },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
  },
});
