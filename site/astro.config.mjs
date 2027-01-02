import cloudflare from '@astrojs/cloudflare';
import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'astro/config';

export default defineConfig({
  adapter: cloudflare({ imageService: 'passthrough' }),
  session: { driver: { entrypoint: 'unstorage/drivers/null' } },
  vite: { plugins: [tailwindcss()] },
});
