import { defineConfig } from 'vite';
import { resolve } from 'node:path';

// The demo relay: one classic script (an IIFE) at dist/relay.js. It runs after
// the site build, so it must not empty dist.
export default defineConfig({
  publicDir: false,
  build: {
    outDir: 'dist',
    emptyOutDir: false,
    target: 'es2022',
    lib: {
      entry: resolve(__dirname, 'relay/relay.ts'),
      formats: ['iife'],
      name: 'LogspyRelay',
      fileName: () => 'relay.js',
    },
  },
});
