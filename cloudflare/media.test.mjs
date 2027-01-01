import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';
import { withPhotoMedia } from './media-worker.mjs';

const post = '30000000-0000-0000-0000-000000000001';
const quotaKey = 'synthetic-quota-key-32-characters';
const cleanupKey = 'synthetic-cleanup-key-32-characters';
const cleanupBatch = '40100000-0000-0000-0000-000000000001';
const orphanPost = '30100000-0000-0000-0000-000000000005';
const secondPost = '30000000-0000-0000-0000-000000000003';
const postgrest = process.env.ALUMNI_TEST_POSTGREST_URL;
const key = process.env.ALUMNI_TEST_JWT_KEY;
if (!postgrest || !key) throw new Error('Run supabase/tests/run-postgrest.sh --media');

const ids = Array.from({ length: 5 }, (_, i) => `20000000-0000-0000-0000-00000000000${i + 1}`);
function jwt(id) {
  const header = Buffer.from('{"alg":"HS256","typ":"JWT"}').toString('base64url');
  const payload = Buffer.from(JSON.stringify({ role: 'authenticated', sub: id })).toString('base64url');
  const claims = `${header}.${payload}`;
  return `${claims}.${createHmac('sha256', key).update(claims).digest('base64url')}`;
}

const [owner, member, admin, pending, outsider] = ids.map(jwt);
const authorized = new Map(ids.map((id, index) => [`Bearer ${jwt(id)}`, id]));
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==', 'base64');

test('private photo upload/download through Workers R2 and real posts RLS', async t => {
  let temporarilyFail = false;
  const auth = createServer(async (req, res) => {
    const actor = authorized.get(req.headers.authorization);
    if (req.url === '/auth/v1/user') {
      res.writeHead(actor ? 200 : 401, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(actor ? { id: actor } : { error: 'invalid token' }));
      return;
    }
    if (temporarilyFail && (req.method === 'PATCH' || req.url === '/rest/v1/rpc/fam_set_bulletin_photo')) {
      res.writeHead(503);
      res.end();
      return;
    }
    try {
      const body = [];
      for await (const chunk of req) body.push(chunk);
      const upstream = await fetch(new URL(req.url.replace(/^\/rest\/v1/, ''), postgrest), {
        method: req.method,
        headers: {
          ...(req.headers.authorization && { authorization: req.headers.authorization }),
          ...(req.headers['content-type'] && { 'Content-Type': req.headers['content-type'] }),
          ...(req.headers.prefer && { Prefer: req.headers.prefer }),
        },
        body: body.length ? Buffer.concat(body) : undefined,
      });
      res.writeHead(upstream.status, { 'Content-Type': 'application/json' });
      res.end(Buffer.from(await upstream.arrayBuffer()));
    } catch {
      res.writeHead(502);
      res.end();
    }
  }).listen(0, '127.0.0.1');
  t.after(() => new Promise(resolve => auth.close(resolve)));
  await once(auth, 'listening');

  const options = {
    modules: ['media-worker.mjs', 'media.mjs', 'public-sharing.mjs'].map(name => ({
      type: 'ESModule', path: fileURLToPath(new URL(name, import.meta.url)),
    })),
    modulesRoot: fileURLToPath(new URL('.', import.meta.url)),
    compatibilityDate: '2026-12-11',
    r2Buckets: ['MEDIA_BUCKET'],
    bindings: {
      SUPABASE_URL: `http://127.0.0.1:${auth.address().port}`,
      SUPABASE_PUBLISHABLE_KEY: 'synthetic-public-key',
      MEDIA_UPLOADS: 'true',
      MEDIA_QUOTA_SECRET: quotaKey,
      MEDIA_CLEANUP_SECRET: cleanupKey,
      MEDIA_CLEANUP_DELETE: 'true',
      MEDIA_ALLOWED_ORIGINS: 'https://example.test',
    },
  };
  const worker = new Miniflare(convertV4MiniflareOptions(options));
  t.after(() => worker.dispose());
  const request = (id, { token, method = 'GET', body, type = 'image/png', origin } = {}) => worker.dispatchFetch(
    `http://localhost/media/photos/${id}`,
    {
      method,
      headers: {
        ...(token && { Authorization: `Bearer ${token}` }),
        ...(body && { 'Content-Type': type }),
        ...(origin && { Origin: origin }),
      },
      body,
    },
  );
  assert.equal((await worker.dispatchFetch('http://localhost/media/health')).status, 200);
  assert.equal((await (await worker.dispatchFetch('http://localhost/media/health')).json()).upload_enabled, true);
  assert.equal((await request(post)).status, 401);
  assert.equal((await request(post, { token: 'invalid' })).status, 401);
  assert.equal((await request(post, { token: pending, method: 'PUT', body: png })).status, 404);
  assert.equal((await request(post, { token: outsider, method: 'PUT', body: png })).status, 404);
  assert.equal((await request(post, { token: admin, method: 'PUT', body: png })).status, 403);
  assert.equal((await request(post, { token: member, method: 'PUT', body: png })).status, 403);
  assert.equal((await request(post, { token: owner, method: 'PUT', body: png, type: 'image/svg+xml' })).status, 415);
  assert.equal((await request(post, { token: owner, method: 'PUT', body: 'not a png' })).status, 415);
  const oversizedDimensions = Buffer.from(png);
  oversizedDimensions.writeUInt32BE(10000, 16);
  assert.equal((await request(post, { token: owner, method: 'PUT', body: oversizedDimensions })).status, 415);
  assert.equal((await request(post, { token: owner, method: 'PUT', body: Buffer.alloc(2 * 1024 * 1024 + 1) })).status, 413);

  const preflight = await request(post, { method: 'OPTIONS', origin: 'https://example.test' });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('access-control-allow-origin'), 'https://example.test');
  const officialPreflight = await request(post, { method: 'OPTIONS', origin: 'https://famedia.web.id' });
  assert.equal(officialPreflight.status, 204);
  assert.equal(officialPreflight.headers.get('access-control-allow-origin'), 'https://famedia.web.id');
  assert.equal((await request(post, { method: 'OPTIONS', origin: 'https://famedia.web.id.example.test' })).status, 403);
  assert.equal((await request(post, { token: owner, origin: 'https://unknown.test' })).status, 403);
  assert.equal((await request(post, { token: owner, method: 'DELETE' })).status, 405);
  assert.equal((await request(post, { token: owner })).status, 404);

  const uploaded = await request(post, { token: owner, method: 'PUT', body: png });
  assert.equal(uploaded.status, 201, await uploaded.text());
  const downloaded = await request(post, { token: member });
  assert.equal(downloaded.status, 200);
  assert.equal(downloaded.headers.get('content-type'), 'image/png');
  assert.equal(downloaded.headers.get('cache-control'), 'private, no-store');
  assert.equal(downloaded.headers.get('x-content-type-options'), 'nosniff');
  assert.deepEqual(Buffer.from(await downloaded.arrayBuffer()), png);
  const retry = await request(post, { token: owner, method: 'PUT', body: png });
  assert.equal(retry.status, 200);
  assert.deepEqual(await retry.json(), { attached: true, created: false });
  const otherPng = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+lmWQAAAAASUVORK5CYII=', 'base64');
  assert.equal((await request(post, { token: owner, method: 'PUT', body: otherPng })).status, 409);
  assert.deepEqual(Buffer.from(await (await request(post, { token: owner })).arrayBuffer()), png);
  assert.equal((await request(post, { token: outsider })).status, 404);
  assert.equal((await request(post, { token: pending })).status, 404);

  // Real RLS checks for commentary media, separate from posts and Inbox.
  const commentId = '41000000-0000-0000-0000-000000000001';
  const createdComment = await fetch(`${postgrest}/post_comments`, {
    method: 'POST', headers: { authorization: `Bearer ${owner}`, 'Content-Type': 'application/json', Prefer: 'return=representation' },
    body: JSON.stringify({ id: commentId, post_id: post, body: 'Foto komentar' }),
  });
  assert.equal(createdComment.status, 201, await createdComment.clone().text());
  const [comment] = await createdComment.json();
  assert.equal(comment.photo_attached, false);
  const commentRequest = (opts = {}) => worker.dispatchFetch(`http://localhost/media/comment-photos/${commentId}`, {
    method: opts.method ?? 'GET',
    headers: { ...(opts.token && { Authorization: `Bearer ${opts.token}` }),
      ...(opts.body && { 'Content-Type': opts.type ?? 'image/png' }) },
    body: opts.body,
  });
  assert.equal((await commentRequest()).status, 401);
  assert.equal((await commentRequest({ token: pending, method: 'PUT', body: png })).status, 404);
  assert.equal((await commentRequest({ token: outsider, method: 'PUT', body: png })).status, 404);
  for (const token of [member, admin]) {
    assert.equal((await commentRequest({ token, method: 'PUT', body: png })).status, 403);
  }
  assert.equal((await commentRequest({ token: owner, method: 'PUT', body: png, type: 'image/svg+xml' })).status, 415);
  temporarilyFail = true;
  assert.equal((await commentRequest({ token: owner, method: 'PUT', body: png })).status, 503);
  assert.equal((await commentRequest({ token: member })).status, 404);
  temporarilyFail = false;
  assert.equal((await commentRequest({ token: owner, method: 'PUT', body: png })).status, 200);
  const commentImage = await commentRequest({ token: member });
  assert.equal(commentImage.status, 200);
  assert.equal(commentImage.headers.get('cache-control'), 'private, no-store');
  assert.deepEqual(Buffer.from(await commentImage.arrayBuffer()), png);
  assert.equal((await commentRequest({ token: owner, method: 'PUT', body: otherPng })).status, 409);
  assert.equal((await commentRequest({ token: outsider })).status, 404);
  assert.equal((await commentRequest({ token: pending })).status, 404);

  // Same authenticated Worker and R2, with admin-only bulletin mutation and
  // version-specific access. Ordinary approved alumni may only view images.
  const bulletinId = '42000000-0000-0000-0000-000000000001';
  const agendaId = '42000000-0000-0000-0000-000000000003';
  const bulletinRequest = (kind, id, { token, method = 'GET', version, previous = '', body, type = 'image/png' } = {}) =>
    worker.dispatchFetch(`http://localhost/media/bulletin-photos/${kind}/${id}${version ? '/' + version : ''}${method === 'PUT' ? '?previous=' + previous : ''}`,
      {method, headers: { ...(token && { Authorization: `Bearer ${token}` }), ...(body && { 'Content-Type': type }) }, body});
  const uploadBulletin = (token, previous = '', body = png) =>
    bulletinRequest('announcement', bulletinId, { token, method: 'PUT', previous, body });
  assert.equal((await uploadBulletin(member)).status, 403);
  assert.equal((await uploadBulletin(pending)).status, 404);
  assert.equal((await uploadBulletin(outsider)).status, 404);
  assert.equal((await bulletinRequest('announcement', bulletinId,
    {token: admin, method: 'PUT', body: png, type: 'image/svg+xml'})).status, 415);
  const official = await uploadBulletin(admin);
  assert.equal(official.status, 201, await official.clone().text());
  const firstKey = (await official.json()).photo_key;
  const getBulletin = (token, version = firstKey) => bulletinRequest('announcement', bulletinId, {token, version});
  assert.equal((await getBulletin()).status, 401);
  assert.equal((await getBulletin(pending)).status, 404);
  assert.equal((await getBulletin(outsider)).status, 404);
  const firstImage = await getBulletin(member);
  assert.equal(firstImage.status, 200);
  assert.equal(firstImage.headers.get('cache-control'), 'private, no-store');
  assert.deepEqual(Buffer.from(await firstImage.arrayBuffer()), png);
  // Interrupted attach leaves the first image available and tracks the
  // abandoned reservation for eventual cleanup; a new try gets a new key.
  temporarilyFail = true;
  assert.equal((await uploadBulletin(admin, firstKey, otherPng)).status, 503);
  assert.equal((await getBulletin(member)).status, 200);
  temporarilyFail = false;
  const replacement = await uploadBulletin(admin, firstKey, otherPng);
  assert.equal(replacement.status, 201, await replacement.clone().text());
  const replacementKey = (await replacement.json()).photo_key;
  assert.notEqual(replacementKey, firstKey);
  assert.equal((await getBulletin(member)).status, 404);
  assert.deepEqual(Buffer.from(await (await getBulletin(member, replacementKey)).arrayBuffer()), otherPng);
  assert.equal((await uploadBulletin(admin, firstKey)).status, 409);
  const agenda = await bulletinRequest('agenda', agendaId, {token: admin, method: 'PUT', body: png});
  assert.equal(agenda.status, 201, await agenda.clone().text());
  const agendaKey = (await agenda.json()).photo_key;
  assert.equal((await bulletinRequest('agenda', agendaId, {token: member, version: agendaKey})).status, 200);
  assert.equal((await bulletinRequest('agenda', agendaId, {token: member, version: replacementKey})).status, 404);
  const clearPhoto = token => fetch(`${postgrest}/rpc/fam_set_bulletin_photo`, {
    method: 'POST', headers: { authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({kind: 'announcement', target_id: bulletinId, new_key: null, previous_key: replacementKey, proof: null}),
  });
  assert.equal(await (await clearPhoto(member)).json(), false);
  assert.equal(await (await clearPhoto(admin)).json(), true);
  assert.equal((await getBulletin(member, replacementKey)).status, 404);

  const blocked = await fetch(`${postgrest}/member_preferences`, {
    method: 'POST',
    headers: { authorization: `Bearer ${owner}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      school_id: '7612b62c-9db4-46a8-8fb2-77be080e25d1', target_id: ids[1], kind: 'block',
    }),
  });
  assert.equal(blocked.status, 201, await blocked.text());
  assert.equal((await request(post, { token: member })).status, 404);
  assert.equal((await commentRequest({ token: member })).status, 404);

  temporarilyFail = true;
  assert.equal((await request(secondPost, { token: owner, method: 'PUT', body: png })).status, 503);
  assert.equal((await request(secondPost, { token: owner })).status, 404);
  temporarilyFail = false;
  assert.equal((await request(secondPost, { token: owner, method: 'PUT', body: png })).status, 200);
  assert.deepEqual(Buffer.from(await (await request(secondPost, { token: owner })).arrayBuffer()), png);

  const bucket = await worker.getR2Bucket('MEDIA_BUCKET');
  await bucket.put(`posts/${orphanPost}/photo`, png);
  await bucket.put(`profiles/${ids[0]}/banner`, png);
  const payload = JSON.stringify({ batch: cleanupBatch, action: 'delete', ids: [orphanPost] });
  const timestamp = String(Math.floor(Date.now() / 1000));
  const signature = createHmac('sha256', cleanupKey).update(`fam-r2-cleanup-v2\n${timestamp}\n${payload}`).digest('hex');
  const cleanup = () => worker.dispatchFetch('http://localhost/media/internal/cleanup', {
    method: 'POST',
    headers: { 'X-FAM-Timestamp': timestamp, 'X-FAM-Signature': signature },
    body: JSON.stringify({ payload }),
  });
  assert.equal((await cleanup()).status, 200);
  assert.equal(await bucket.head(`posts/${orphanPost}/photo`), null);
  assert.ok(await bucket.head(`profiles/${ids[0]}/banner`));
  assert.equal((await cleanup()).status, 409);

  const disabled = new Miniflare(convertV4MiniflareOptions({ ...options, bindings: { ...options.bindings, MEDIA_UPLOADS: 'false' } }));
  t.after(() => disabled.dispose());
  assert.equal((await (await disabled.dispatchFetch('http://localhost/media/health')).json()).upload_enabled, false);
  assert.equal((await disabled.dispatchFetch(`http://localhost/media/photos/${post}`, {
    method: 'PUT', headers: { Authorization: `Bearer ${owner}`, 'Content-Type': 'image/png' }, body: png,
  })).status, 503);
});


test('the adapter preserves legacy FCM and changes only the health capability', async () => {
  const routed = withPhotoMedia({
    async fetch(request) {
      if (new URL(request.url).pathname === '/push/send') return Response.json({ sent: true }, { status: 202 });
      return Response.json({ service: 'FAM Media API', upload_enabled: false });
    },
  });
  const env = {
    MEDIA_BUCKET: {}, MEDIA_UPLOADS: 'true', MEDIA_QUOTA_SECRET: quotaKey,
    SUPABASE_URL: 'https://example.invalid', SUPABASE_PUBLISHABLE_KEY: 'test-only',
  };
  const health = await routed.fetch(new Request('https://example.test/'), env);
  assert.deepEqual(await health.json(), { service: 'FAM Media API', upload_enabled: true });
  const push = await routed.fetch(new Request('https://example.test/push/send', { method: 'POST' }), env);
  assert.equal(push.status, 202);
  assert.deepEqual(await push.json(), { sent: true });
});


test('media quota switch blocks uploads or all media before upstream calls, preserves push', async () => {
  const routed = withPhotoMedia({fetch: async () => Response.json({sent:true})});
  const env = {MEDIA_BUCKET:{}, MEDIA_UPLOADS:'true', SUPABASE_URL:'https://example.invalid', SUPABASE_PUBLISHABLE_KEY:'test-only', MEDIA_QUOTA_MODE:'limited'};
  const url = 'https://example.test/media/photos/' + post;
  const req = method => new Request(url, {method, headers:{Authorization:'Bearer test'}});
  assert.equal((await routed.fetch(req('PUT'),env)).status,503);
  assert.equal((await (await routed.fetch(new Request('https://example.test/media/health'),env)).json()).upload_enabled,false);
  env.MEDIA_QUOTA_MODE='maintenance';
  assert.equal((await routed.fetch(req('GET'),env)).status,503);
  assert.equal((await routed.fetch(new Request('https://example.test/push/send',{method:'POST'}),env)).status,200);
  env.MEDIA_QUOTA_MODE='invalid';
  assert.equal((await routed.fetch(req('GET'),env)).status,503);
});
