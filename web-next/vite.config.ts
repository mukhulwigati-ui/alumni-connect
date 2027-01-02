import adapter from '@sveltejs/adapter-node';
import cfAdapter from '@sveltejs/adapter-cloudflare';
import { sveltekit } from '@sveltejs/kit/vite';
import { defineConfig } from 'vite';
export default defineConfig({plugins:[sveltekit({
 adapter: process.env.FAM_BUILD_TARGET === 'cloudflare' ? cfAdapter() : adapter(),
 csp: { mode: 'auto', directives: {
  'default-src': ['self'], 'script-src': ['self'], 'style-src': ['self', 'unsafe-inline'],
  'img-src': ['self', 'data:'], 'connect-src': ['self'], 'object-src': ['none'], 'base-uri': ['none'],
  'form-action': ['self'], 'frame-ancestors': ['none'], 'frame-src': ['https://www.youtube-nocookie.com']
 }}
})]});
