import { defineConfig } from 'vite';

export default defineConfig({
  optimizeDeps: {
    exclude: ['harper.js'],
  },
  worker: {
    format: 'es',
  },
});
