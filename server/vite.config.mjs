import { defineConfig } from 'vite';
import path from 'path';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import svgr from 'vite-plugin-svgr';

/**
 * Demo mode only: load the in-browser relay (served next to the panel at
 * ../relay.js) before any panel code, so API and socket calls reach it.
 */
const demoRelay = () => ({
  name: 'logspy-demo-relay',
  transformIndexHtml: {
    order: 'pre',
    handler: () => [
      {
        tag: 'script',
        attrs: { src: '../relay.js' },
        injectTo: 'head-prepend',
      },
    ],
  },
});

export default ({ command, mode }) => {
  const isProd = command === 'build';
  const isDemo = mode === 'demo';

  return defineConfig({
    base: './',
    build: {
      target: ['chrome100'],
      sourcemap: isDemo ? false : isProd ? 'hidden' : true,
      outDir: isDemo ? 'dist-demo' : 'dist',
      rollupOptions: {
        onwarn(warning, defaultHandler) {
          if (warning.code === 'SOURCEMAP_ERROR') {
            return;
          }

          defaultHandler(warning);
        },
        output: {
          manualChunks: {
            react: ['react'],
            'react-dom': ['react-dom'],
            'react-router-dom': ['react-router-dom'],
          },
        },
      },
    },
    resolve: {
      alias: [{ find: '@', replacement: path.join(__dirname, './src') }],
    },
    plugins: [
      react(),
      tailwindcss(),
      svgr(),
      isDemo && demoRelay(),
    ],
    server: {
      allowedHosts: true,
    },
  });
};
