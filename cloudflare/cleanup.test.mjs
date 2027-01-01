import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';
import { handleMedia } from './media.mjs';

const post = '30000000-0000-0000-0000-000000000001';
const batch = '40000000-0000-0000-0000-000000000001';
const secret = 'synthetic-test-secret-32-characters';
const path = 'https://worker.example.test/media/internal/cleanup';

function request({ ids = [post], action = 'delete', key = secret, offset = 0 } = {}) {
  const payload = JSON.stringify({ ids, action, batch });
  const timestamp = String(Math.floor(Date.now() / 1000) + offset);
  const signature = createHmac('sha256', key).update(`fam-r2-cleanup-v2\n${timestamp}\n${payload}`).digest('hex');
  return new Request(path, {
    method: 'POST',
    body: JSON.stringify({ payload }),
    headers: { 'X-FAM-Timestamp': timestamp, 'X-FAM-Signature': signature },
  });
}

test('cleanup claims the batch once and previews without touching R2', async t => {
  const calls = [];
  let claimed = false;
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url.href, 'https://db.example.test/rest/v1/rpc/fam_claim_r2_cleanup');
    assert.equal(options.headers.apikey, 'test-public');
    assert.deepEqual(JSON.parse(options.body), {
      batch_id: batch,
      proof: createHmac('sha256', secret).update(`fam-r2-claim-v2\n${batch}`).digest('hex'),
    });
    if (claimed) return Response.json(false);
    claimed = true;
    return Response.json(true);
  });
  const env = {
    SUPABASE_URL: 'https://db.example.test',
    SUPABASE_PUBLISHABLE_KEY: 'test-public',
    MEDIA_BUCKET: { delete: async keys => calls.push(keys) },
  };
  assert.equal((await handleMedia(request(), env)).status, 503);
  env.MEDIA_CLEANUP_SECRET = secret;
  assert.equal((await handleMedia(request({ key: 'wrong' }), env)).status, 401);
  assert.equal((await handleMedia(request({ offset: -301 }), env)).status, 401);
  for (const ids of [[post, post], ['avatars/user'], [post, '../banner']]) {
    assert.equal((await handleMedia(request({ ids }), env)).status, 400);
  }
  assert.equal((await handleMedia(request(), env)).status, 503);
  assert.deepEqual(await (await handleMedia(request({ action: 'preview' }), env)).json(),
    { batch, action: 'preview', count: 1 });
  assert.deepEqual(calls, []);
  assert.equal((await handleMedia(request({ action: 'preview' }), env)).status, 409);

  env.MEDIA_CLEANUP_DELETE = 'true';
  claimed = false;
  assert.deepEqual(await (await handleMedia(request(), env)).json(), { batch, action: 'delete', count: 1 });
  assert.equal((await handleMedia(request(), env)).status, 409);
  assert.deepEqual(calls, [[`posts/${post}/photo`]]);
  claimed = false;
  env.MEDIA_BUCKET.delete = async () => { throw Error('temporary failure'); };
  assert.equal((await handleMedia(request(), env)).status, 503);
});

test('comment cleanup uses a distinct signed claim and never deletes post keys', async t => {
  const calls = [];
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url.href, 'https://db.example.test/rest/v1/rpc/fam_claim_comment_photo_cleanup');
    assert.deepEqual(JSON.parse(options.body), {
      batch_id: batch,
      proof: createHmac('sha256', secret).update(`fam-r2-comment-claim-v1\n${batch}`).digest('hex'),
    });
    return Response.json(true);
  });
  const env = {
    SUPABASE_URL: 'https://db.example.test', SUPABASE_PUBLISHABLE_KEY: 'test-public',
    MEDIA_CLEANUP_SECRET: secret, MEDIA_CLEANUP_DELETE: 'true',
    MEDIA_BUCKET: { delete: async keys => calls.push(keys) },
  };
  const payload = JSON.stringify({ ids: [post], action: 'delete', batch, kind: 'comment' });
  const timestamp = String(Math.floor(Date.now() / 1000));
  const signature = createHmac('sha256', secret).update(`fam-r2-cleanup-v2\n${timestamp}\n${payload}`).digest('hex');
  const req = new Request(path, { method: 'POST', body: JSON.stringify({payload}),
    headers: {'X-FAM-Timestamp':timestamp,'X-FAM-Signature':signature} });
  assert.deepEqual(await (await handleMedia(req,env)).json(), {batch,action:'delete',count:1,kind:'comment'});
  assert.deepEqual(calls, [[`comment-photos/${post}/photo`]]);
});

test('bulletin cleanup uses a distinct signed claim and never deletes post or comment keys', async t => {
  const calls = [];
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url.href, 'https://db.example.test/rest/v1/rpc/fam_claim_bulletin_photo_cleanup');
    assert.deepEqual(JSON.parse(options.body), {
      batch_id: batch,
      proof: createHmac('sha256', secret).update(`fam-r2-bulletin-claim-v1\n${batch}`).digest('hex'),
    });
    return Response.json(true);
  });
  const env = {
    SUPABASE_URL: 'https://db.example.test', SUPABASE_PUBLISHABLE_KEY: 'test-public',
    MEDIA_CLEANUP_SECRET: secret, MEDIA_CLEANUP_DELETE: 'true',
    MEDIA_BUCKET: { delete: async keys => calls.push(keys) },
  };
  const payload = JSON.stringify({ ids: [post], action: 'delete', batch, kind: 'bulletin' });
  const timestamp = String(Math.floor(Date.now() / 1000));
  const signature = createHmac('sha256', secret).update(`fam-r2-cleanup-v2\n${timestamp}\n${payload}`).digest('hex');
  const req = new Request(path, { method: 'POST', body: JSON.stringify({payload}),
    headers: {'X-FAM-Timestamp':timestamp,'X-FAM-Signature':signature} });
  assert.deepEqual(await (await handleMedia(req,env)).json(), {batch,action:'delete',count:1,kind:'bulletin'});
  assert.deepEqual(calls, [[`bulletin-photos/${post}/photo`]]);
});
