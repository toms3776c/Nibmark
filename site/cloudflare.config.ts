import { bindings, defineConfig } from 'cf/config';

export default defineConfig({
  worker: {
    name: 'nibmark',
    compatibilityDate: '2026-12-01',
    assets: { notFoundHandling: '404-page' },
    env: {
      DOWNLOADS: bindings.r2({ name: 'nibmark-downloads' }),
    },
  },
});
