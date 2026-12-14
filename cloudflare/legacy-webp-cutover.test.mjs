import assert from 'node:assert/strict';
import test from 'node:test';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';

test('an R2 WebP replacement preserves the backup and rejects a stale source ETag', async () => {
  const worker = new Miniflare(convertV4MiniflareOptions({
    modules: true,
    script: 'export default {fetch: () => new Response("synthetic test")}',
    r2Buckets: ['MEDIA', 'BACKUPS'],
  }));
  try {
    const media = await worker.getR2Bucket('MEDIA');
    const backups = await worker.getR2Bucket('BACKUPS');
    const key = 'posts/30000000-0000-0000-0000-000000000001/photo';
    const source = 'synthetic source image';
    const updated = 'synthetic concurrent change';
    const replacement = 'synthetic WebP bytes';
    await media.put(key, source, { httpMetadata: { contentType: 'image/png' } });
    const old = await media.get(key);
    const backupKey = `${key}/${old.etag}`;
    await backups.put(backupKey, await old.arrayBuffer(), {
      onlyIf: { etagDoesNotMatch: '*' },
      httpMetadata: old.httpMetadata,
    });

    await media.put(key, updated, { httpMetadata: { contentType: 'image/jpeg' } });
    const stale = await media.put(key, replacement, {
      onlyIf: { etagMatches: old.etag },
      httpMetadata: { contentType: 'image/webp' },
    });
    assert.equal(stale, null);
    assert.equal(await (await media.get(key)).text(), updated);

    const current = await media.get(key);
    const currentBackup = `${key}/${current.etag}`;
    await backups.put(currentBackup, await current.arrayBuffer(), {
      onlyIf: { etagDoesNotMatch: '*' },
      httpMetadata: current.httpMetadata,
    });
    const replaced = await media.put(key, replacement, {
      onlyIf: { etagMatches: current.etag },
      httpMetadata: { contentType: 'image/webp' },
    });
    assert.ok(replaced);
    const now = await media.get(key);
    assert.equal(now.httpMetadata.contentType, 'image/webp');
    assert.equal(await now.text(), replacement);
    assert.equal(await (await backups.get(backupKey)).text(), source);
    assert.equal(await (await backups.get(currentBackup)).text(), updated);
  } finally {
    await worker.dispose();
  }
});
