import { fileURLToPath } from 'node:url';
import { defineConfig, type Connect, type Plugin } from 'vite';

/** `vercel.json` rewrites /marketplace to the marketplace page; the dev and preview servers do the same. */
const marketplacePath: Connect.NextHandleFunction = (req, _res, next) => {
  if (req.url === '/marketplace' || req.url?.startsWith('/marketplace?')) req.url = req.url.replace('/marketplace', '/marketplace/');
  next();
};

const marketplace: Plugin = {
  name: 'dear-marketplace-path',
  configureServer: server => { server.middlewares.use(marketplacePath); },
  configurePreviewServer: server => { server.middlewares.use(marketplacePath); },
};

// Two pages: the app at / and the public integration marketplace at /marketplace.
export default defineConfig({
  plugins: [marketplace],
  build: {
    rollupOptions: {
      input: {
        main: fileURLToPath(new URL('./index.html', import.meta.url)),
        marketplace: fileURLToPath(new URL('./marketplace/index.html', import.meta.url)),
      },
    },
  },
});
