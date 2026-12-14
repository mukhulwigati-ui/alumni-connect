import { handlePublicSharing } from './public-sharing.mjs';
import { handleMedia, uploadEnabled } from './media.mjs';

export function withPhotoMedia(legacy) {
  return {
    ...legacy,
    async fetch(request, env, ctx) {
      const sharing = await handlePublicSharing(request, env);
      if (sharing) return sharing;

      // A zone route must pass non-sharing traffic to the existing Pages origin.
      if (new URL(request.url).origin === 'https://famedia.web.id') return fetch(request);

      const media = await handleMedia(request, env);
      if (media) return media;

      const response = await legacy.fetch(request, env, ctx);
      if (request.method !== 'GET' || new URL(request.url).pathname !== '/' ||
          !response.ok || !response.headers.get('Content-Type')?.includes('application/json')) {
        return response;
      }
      // Keep the deployed health response and FCM handler, and update its media capability flag.
      const payload = await response.clone().json().catch(() => null);
      if (!payload || !Object.hasOwn(payload, 'upload_enabled')) return response;
      payload.upload_enabled = uploadEnabled(env);
      const headers = new Headers(response.headers);
      for (const name of ['content-length', 'content-encoding', 'etag']) headers.delete(name);
      headers.set('Cache-Control', 'no-store');
      return Response.json(payload, { headers, status: response.status });
    },
  };
}

export default withPhotoMedia({
  fetch() { return new Response('Not found', { status: 404 }); },
});
