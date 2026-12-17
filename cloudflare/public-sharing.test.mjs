import assert from 'node:assert/strict';
import { test } from 'node:test';
import { withPhotoMedia } from './media-worker.mjs';

const id = '30000000-0000-0000-0000-000000000001';
const privateId = '30000000-0000-0000-0000-000000000002';
const site = 'https://fam-media-api.mukhulwigati.workers.dev';
const appSite = 'https://famedia.web.id';
const status = '1000000001';
const handle = 'alumni_test';
const worker = withPhotoMedia({ fetch: () => new Response('legacy') });

test('public previews expose only the sanitized story, photo and metadata', async (t) => {
  let visible = true;
  let photoReads = 0;
  const bytes = new Uint8Array([82, 73, 70, 70]);
  const calls = [];
  t.mock.method(globalThis, 'fetch', async (target, options) => {
    const parameters = JSON.parse(options.body);
    calls.push(target.pathname);
    assert.equal(options.headers.apikey, 'publishable-key');
    assert.equal(options.headers.Authorization, undefined);
    assert.equal(options.redirect, 'manual');
    if (target.pathname.endsWith('/fam_public_status_sitemap')) {
      return Response.json(visible ? [{ id, status_id: status, mention_handle: handle }] : []);
    }
    if (target.pathname.endsWith('/fam_public_story')) {
      return Response.json(visible && (parameters.post_id === id || parameters.requested_status === status) ? [{
        id, status_id: status, mention_handle: handle, body: 'Acara & <script>alert(1)</script>\nJadwal temu alumni',
        created_at: '2026-12-14T10:00:00Z', photo_attached: true,
        private_member_email: 'hidden@example.org', comments: 'inbox content', likes: 12, replies: 3, reposts: 2, views: 1500,
      }] : []);
    }
    if (target.pathname.endsWith('/fam_photo_preview_id')) return Response.json(null);
    assert.match(parameters.signature, /^[0-9a-f]{64}$/);
    assert.equal(parameters.post_id, id);
    return Response.json(visible);
  });
  const env = {
    FAM_PUBLIC_SHARING: 'true',
    FAM_ANDROID_CERT_SHA256: 'ab'.repeat(32),
    SUPABASE_URL: 'https://database.example',
    SUPABASE_PUBLISHABLE_KEY: 'publishable-key',
    MEDIA_QUOTA_SECRET: 'test-private-quota-binding-32-characters',
    MEDIA_BUCKET: {
      async get(key) {
        assert.equal(key, `posts/${id}/photo`);
        photoReads++;
        return { body: bytes, size: bytes.length, httpMetadata: { contentType: 'image/webp' } };
      },
    },
  };
  const request = (path, init = {}) => worker.fetch(new Request(site + path, init), env);
  for (const client of ['WhatsApp', 'facebookexternalhit', 'TelegramBot', 'Twitterbot', 'Googlebot']) {
    const response = await request('/post/' + id, { headers: { 'User-Agent': client } });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('X-Robots-Tag'), 'index, follow');
    assert.equal(response.headers.get('Cache-Control'), 'private, no-store');
    const html = await response.text();
    assert.match(html, /property="og:title"/);
    assert.match(html, /property="og:description"/);
    assert.match(html, /name="twitter:card" content="summary_large_image"/);
    assert.ok(html.includes(`rel="canonical" href="${appSite}/${handle}/status/${status}"`));
    assert.ok(html.includes(`property="og:image" content="${appSite}/thumbnail/${id}.jpg"`));
    assert.ok(html.includes(`?status=${status}&amp;join=1`));
    assert.ok(html.includes('application/ld+json'));
    assert.match(html, /12 Suka/);
    assert.match(html, /3 Balasan/);
    assert.match(html, /2 Repost\/kutipan/);
    assert.match(html, /1\.500 Tayangan/);
    assert.ok(html.includes('readonly value="' + appSite + '/' + handle + '/status/' + status + '"'));
    assert.ok(html.includes('https://wa.me/?text='));
    assert.ok(html.includes('https://t.me/share/url?url='));
    assert.ok(html.includes('"name":"@alumni_test"'));
    assert.ok(html.includes('<p>Jadwal temu alumni</p>'));
    assert.ok(!html.includes('<p>Acara'));
    assert.ok(html.includes('\\u003cscript>'));
    assert.doesNotMatch(html, /<script>alert|hidden@example\.org|inbox content/);
  }
  const numericRequest = (username = handle) => worker.fetch(new Request(appSite + '/' + username + '/status/' + status), env);
  const numericPage = await numericRequest();
  assert.equal(numericPage.status, 200);
  assert.ok((await numericPage.text()).includes(appSite + '/' + handle + '/status/' + status));
  const changedHandle = await numericRequest('old_handle');
  assert.equal(changedHandle.status, 302);
  assert.equal(changedHandle.headers.get('Location'), appSite + '/' + handle + '/status/' + status);
  const slugPage = await request('/post/acara-script-alert-1-script/' + id);
  assert.equal(slugPage.status, 200);
  assert.match(await slugPage.text(), /property="og:image"/);
  const association = await (await request('/.well-known/assetlinks.json')).json();
  assert.equal(association[0].target.package_name, 'id.alumniconnect.alumni_connect');
  assert.equal(association[0].target.sha256_cert_fingerprints[0], Array(32).fill('AB').join(':'));
  assert.match(await (await request('/robots.txt')).text(), /Sitemap:/);
  const sitemap = await request('/sitemap.xml');
  assert.equal(sitemap.status, 200);
  assert.match(sitemap.headers.get('Content-Type'), /application\/xml/);
  assert.ok((await sitemap.text()).includes(`<loc>${appSite}/${handle}/status/${status}</loc>`));
  const image = await request('/share-media/' + id);
  assert.equal(image.status, 200);
  assert.equal(image.headers.get('X-Robots-Tag'), 'noindex');
  assert.deepEqual(new Uint8Array(await image.arrayBuffer()), bytes);
  assert.equal(photoReads, 1);

  visible = false;
  const privateStatusPage = await numericRequest();
  assert.equal(privateStatusPage.status, 404);
  assert.match(privateStatusPage.headers.get('X-Robots-Tag'), /noindex/);
  const privateStatusHtml = await privateStatusPage.text();
  assert.ok(privateStatusHtml.includes(`?status=${status}`));
  assert.ok(privateStatusHtml.includes(`?status=${status}&amp;join=1`));
  assert.doesNotMatch(privateStatusHtml, /og:title|og:image|Jadwal temu alumni|hidden@example\.org/);
  for (const key of [id, privateId]) {
    const response = await request('/post/' + key);
    assert.equal(response.status, 404);
    assert.match(response.headers.get('X-Robots-Tag'), /noindex/);
    assert.doesNotMatch(await response.text(), /og:title|Jadwal temu alumni/);
  }
  assert.equal((await request('/share-media/' + id)).status, 404);
  assert.equal(photoReads, 1);
  assert.deepEqual((await (await request('/sitemap.xml')).text()).match(/<loc>[^<]+<\/loc>/g), ['<loc>' + appSite + '/</loc>']);
  assert.equal((await request('/post/' + id, { method: 'PUT' })).status, 405);
  assert.equal((await request('/?post=' + id)).status, 200);
  assert.ok(calls.every((path) => path.startsWith('/rest/v1/rpc/fam_')));
});

test('disabled or unavailable backend cannot expose an opted-in story', async (t) => {
  const req = () => new Request(`${site}/post/${id}`);
  const env = { SUPABASE_URL: 'https://database.example', SUPABASE_PUBLISHABLE_KEY: 'test' };
  const backend = t.mock.method(globalThis, 'fetch', async () => new Response(null, { status: 503 }));
  assert.equal((await worker.fetch(req(), env)).status, 503);
  assert.equal(backend.mock.callCount(), 0);
  const response = await worker.fetch(req(), { ...env, FAM_PUBLIC_SHARING: 'true' });
  assert.equal(response.status, 503);
  assert.match(response.headers.get('X-Robots-Tag'), /noindex/);
});


test('main domain forwards ordinary website requests to Pages without using RPC or FCM', async (t) => {
  const paths = ['/', '/?post=' + id, '/main.dart.js', '/assets/images/fam_logo.png', '/.well-known/assetlinks.json'];
  const seen = [];
  t.mock.method(globalThis, 'fetch', async (request) => {
    assert.ok(request instanceof Request);
    assert.equal(new URL(request.url).origin, appSite);
    seen.push(new URL(request.url).pathname + new URL(request.url).search);
    return new Response('Pages origin', { status: 200 });
  });
  const env = { FAM_PUBLIC_SHARING: 'true' };
  for (const path of paths) {
    const response = await worker.fetch(new Request(appSite + path), env);
    assert.equal(response.status, 200);
    assert.equal(await response.text(), 'Pages origin');
  }
  assert.deepEqual(seen, paths);
});


test('RPC redirects are rejected without following or exposing private content', async (t) => {
  const upstream = t.mock.method(globalThis, 'fetch', async (target, options) => {
    assert.equal(options.redirect, 'manual');
    return new Response(null, { status: 302, headers: { Location: 'https://example.invalid/' } });
  });
  const response = await worker.fetch(new Request(site + '/post/' + privateId), {
    FAM_PUBLIC_SHARING: 'true',
    SUPABASE_URL: 'https://database.example',
    SUPABASE_PUBLISHABLE_KEY: 'test',
  });
  assert.equal(response.status, 503);
  assert.match(response.headers.get('X-Robots-Tag'), /noindex/);
  assert.equal(upstream.mock.callCount(), 1);
  assert.doesNotMatch(await response.text(), /og:title|og:image/);
});

test('numeric sitemap revalidates visibility before 304 and drops invalid and duplicate links', async t => {
  const env = { FAM_PUBLIC_SHARING: 'true', SUPABASE_URL: 'https://database.example', SUPABASE_PUBLISHABLE_KEY: 'test' };
  const row = { mention_handle: handle, status_id: status };
  let rows = [row, row, { ...row, mention_handle: '../member' }, { ...row, status_id: '0' },
    { ...row, status_id: '9223372036854775808' }, { id: privateId }, null];
  const backend = t.mock.method(globalThis, 'fetch', async url => {
    assert.equal(url.pathname, '/rest/v1/rpc/fam_public_status_sitemap');
    assert.equal(url.searchParams.get('select'), 'status_id,mention_handle');
    return rows ? Response.json(rows) : new Response(null, { status: 503 });
  });
  const get = (tag, method = 'GET') => worker.fetch(new Request(appSite + '/sitemap.xml', {
    method, headers: tag ? { 'If-None-Match': tag } : {},
  }), env);
  const first = await get();
  assert.equal(first.status, 200);
  assert.match(first.headers.get('Cache-Control'), /private, no-cache, must-revalidate/);
  const tag = first.headers.get('ETag');
  assert.match(tag, /^"[a-f0-9]{64}"$/);
  const body = await first.text();
  assert.equal(body.match(/<loc>/g).length, 2);
  assert.ok(body.includes('<loc>' + appSite + '/</loc>'));
  assert.ok(body.includes('<loc>' + appSite + '/' + handle + '/status/' + status + '</loc>'));
  const repeat = await get('"old", W/' + tag);
  assert.equal(repeat.status, 304);
  assert.equal(await repeat.text(), '');
  const head = await get(null, 'HEAD');
  assert.equal(head.headers.get('ETag'), tag);
  assert.equal(await head.text(), '');
  rows = [];
  const revoked = await get(tag);
  assert.equal(revoked.status, 200);
  assert.notEqual(revoked.headers.get('ETag'), tag);
  assert.deepEqual((await revoked.text()).match(/<loc>[^<]+<\/loc>/g), ['<loc>' + appSite + '/</loc>']);
  rows = null;
  const offline = await get(tag);
  assert.equal(offline.status, 503);
  assert.equal(offline.headers.get('ETag'), null);
  assert.equal(backend.mock.callCount(), 5);
});

test('long first lines remain complete and never duplicate the headline', async t => {
  const body = 'Pesan panjang '.repeat(12).trim();
  t.mock.method(globalThis, 'fetch', async () => Response.json([{
    id, status_id: status, mention_handle: handle, body, created_at: '2026-12-14T10:00:00Z',
  }]));
  const page = await worker.fetch(new Request(appSite + '/' + handle + '/status/' + status),
    { FAM_PUBLIC_SHARING: 'true', SUPABASE_URL: 'https://database.example', SUPABASE_PUBLISHABLE_KEY: 'test' });
  const article = (await page.text()).split('<article>')[1].split('</article>')[0];
  assert.ok(article.includes('<h1>Postingan alumni</h1><p>' + body + '</p>'));
});

test('photo-only card uses opt-in, hides all content and leaves member navigation intact', async t => {
  let approved = true;
  t.mock.method(globalThis, 'fetch', async url => {
    assert.match(String(url), /rpc\/fam_photo_preview_id$/);
    return Response.json(approved ? id : null);
  });
  const env = { FAM_PUBLIC_SHARING: 'true', SUPABASE_URL:'https://database.example', SUPABASE_PUBLISHABLE_KEY:'test' };
  for (const path of ['/foto/' + status, '/?status=' + status, '/?status=' + status + '/']) {
    const res = await worker.fetch(new Request(appSite + path, {headers:{'user-agent':'WhatsApp'}}), env);
    assert.match(res.headers.get('X-Robots-Tag'), /noindex/);
    const html = await res.text();
    assert.ok(html.includes('property="og:image" content="' + appSite + '/thumbnail/' + id + '.jpg?v=2"'));
    assert.ok(html.includes('href="' + appSite + '/?status=' + status + '"'));
  }
  approved = false;
  const html = await (await worker.fetch(new Request(appSite + '/foto/' + status), env)).text();
  assert.ok(!html.includes(id) && html.includes('fam_logo'));
  const {handlePublicSharing} = await import('./public-sharing.mjs');
  assert.equal(await handlePublicSharing(new Request(appSite + '/?status=' + status), env), null);
});

test('JPEG cache checks access for GET and HEAD, rejects revoked images and skips conversion for hits', async t => {
  let result = 'miss';
  let conversions = 0;
  const jpeg = new Uint8Array([255,216,255,224,255,217]);
  t.mock.method(globalThis, 'fetch', async (url, init) => {
    if (url.pathname === '/rest/v1/rpc/fam_card_jpeg') {
      assert.deepEqual(JSON.parse(init.body), {target:id});
      return Response.json(result);
    }
    conversions++;
    assert.equal(url.pathname, '/functions/v1/fam-photo-card/' + id + '.jpg');
    return new Response(jpeg, {headers:{'content-type':'image/jpeg'}});
  });
  const get = (method='GET') => worker.fetch(new Request(appSite + '/thumbnail/' + id + '.jpg?v=2',{method}),
    {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',SUPABASE_PUBLISHABLE_KEY:'test'});
  assert.equal((await get()).headers.get('content-type'), 'image/jpeg');
  result = Buffer.from(jpeg).toString('base64') + '\n';
  assert.deepEqual(new Uint8Array(await (await get()).arrayBuffer()),jpeg);
  const head = await get('HEAD');
  assert.equal(head.headers.get('content-length'),'6');
  assert.equal(head.body,null);
  result = null;
  assert.equal((await get()).status,404);
  assert.equal(conversions,1);
});

test('public YouTube shares use the official video thumbnail without fetching video data', async t => {
  let body, photo_attached=false;
  t.mock.method(globalThis,'fetch', async url => {
    if (url.pathname === '/oembed') return new Response(null,{status:404});
    assert.equal(url.pathname,'/rest/v1/rpc/fam_public_story');
    return Response.json([{id,status_id:status,mention_handle:handle,body,photo_attached}]);
  });
  const page = async () => (await worker.fetch(new Request(appSite + '/' + handle + '/status/' + status),
    {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',SUPABASE_PUBLISHABLE_KEY:'test'})).text();
  for (const url of ['www.youtube.com/watch?v=HMfj3Zba-2A','youtu.be/HMfj3Zba-2A?si=test','youtube.com/shorts/HMfj3Zba-2A','m.youtube.com/live/HMfj3Zba-2A','youtube.com/embed/HMfj3Zba-2A']) {
    body='https://' + url;
    const html=await page();
    assert.ok(html.includes('property="og:image" content="https://i.ytimg.com/vi/HMfj3Zba-2A/hqdefault.jpg"'));
    assert.ok(html.includes('Tonton di YouTube') && !html.includes('fam_logo'));
    assert.ok(html.includes('https://www.youtube-nocookie.com/embed/HMfj3Zba-2A'));
    assert.ok(html.includes('loading="lazy"'));
  }
  for (const url of ['youtube.com.invalid/watch?v=HMfj3Zba-2A','evil@youtube.com/watch?v=HMfj3Zba-2A','youtu.be/short']) {
    body='https://' + url;
    assert.ok((await page()).includes('fam_logo'));
  }
  body='Kegiatan FAM\nhttps://youtu.be/HMfj3Zba-2A';
  assert.ok((await page()).includes('<h1>Kegiatan FAM</h1>'));
  photo_attached=true;
  assert.ok((await page()).includes('property="og:image" content="' + appSite + '/thumbnail/' + id + '.jpg"'));
});

test('titles cache by video ID while each public caption and permission are fetched afresh', async t => {
  const store = new Map();
  const prior = globalThis.caches;
  globalThis.caches = {default:{
    match:async key => store.get(key.url)?.clone(),
    put:async (key, value) => { store.set(key.url,value); }
  }};
  t.after(()=>{ if (prior) globalThis.caches=prior; else delete globalThis.caches; });
  let calls=0, visible=true, body='Kabar <FAM> & alumni\nhttps://youtu.be/HMfj3Zba-2A?si=secret';
  t.mock.method(globalThis, 'fetch',async (url, opts)=>{
    if (url.hostname==='www.youtube.com') {
      calls++;
      assert.equal(url.pathname,'/oembed');
      assert.equal(url.searchParams.get('url'),'https://www.youtube.com/watch?v=HMfj3Zba-2A');
      assert.equal(opts.redirect,'manual');
      return Response.json({title:'Belajar "Bersama" & <Teman>'});
    }
    return Response.json(visible?[{id,status_id:status,mention_handle:handle,body}]:[]);
  });
  const page=async()=> (await worker.fetch(new Request(appSite+'/'+handle+'/status/'+status),
    {FAM_PUBLIC_SHARING:'true',SUPABASE_URL:'https://database.example',SUPABASE_PUBLISHABLE_KEY:'test'})).text();
  const html=await page();
  assert.match(html,/og:title" content="Belajar &quot;Bersama&quot; &amp; &lt;Teman&gt;"/);
  assert.match(html,/og:description" content="Kabar &lt;FAM&gt; &amp; alumni"/);
  assert.ok(!html.includes('si=secret'));
  body='https://www.youtube.com/watch?v=HMfj3Zba-2A';
  assert.ok((await page()).includes('Tonton video yang dibagikan anggota FAM.'));
  const card = await worker.fetch(new Request(appSite+'/youtube-title/HMfj3Zba-2A'),{FAM_PUBLIC_SHARING:'true'});
  assert.deepEqual(await card.json(),{title:'Belajar "Bersama" & <Teman>'});
  assert.equal(calls,1);
  visible=false;
  assert.ok(!(await page()).includes('Belajar'));
});


test('public rate limiting rejects flood before contacting the backend', async t => {
  const fetch = t.mock.method(globalThis, 'fetch', async url => Response.json(url.pathname.endsWith('/fam_photo_preview_id') ? null : []));
  let allowed = true;
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',
    SUPABASE_PUBLISHABLE_KEY:'test', FAM_PUBLIC_RATE_LIMIT:{
      limit: async ({key}) => { assert.equal(key, '192.0.2.5'); return {success:allowed}; }
    }};
  const request = () => new Request(appSite + '/' + handle + '/status/' + status,
    {headers:{'CF-Connecting-IP':'192.0.2.5'}});
  assert.equal((await worker.fetch(request(),env)).status,404);
  const count = fetch.mock.callCount();
  allowed = false;
  const blocked = await worker.fetch(request(),env);
  assert.equal(blocked.status,429);
  assert.equal(blocked.headers.get('Retry-After'),'60');
  assert.equal(fetch.mock.callCount(),count);
});

test('Android browser-only reader resolves public stories and never reveals private ones', async t => {
  let visible = true;
  t.mock.method(globalThis, 'fetch', async (target, opts) => {
    assert.equal(target.pathname, '/rest/v1/rpc/fam_public_story');
    const selector = JSON.parse(opts.body);
    assert.ok(selector.post_id === id || selector.requested_status === status);
    return Response.json(visible ? [{id, status_id:status, mention_handle:handle, body:'Kabar publik'}] : []);
  });
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example', SUPABASE_PUBLISHABLE_KEY:'test'};
  for (const query of ['status=' + status, 'post=' + id]) {
    const request = () => new Request(site + '/baca?' + query);
    visible = true;
    const response = await worker.fetch(request(),env);
    assert.equal(response.status,200);
    assert.match(await response.text(), /Kabar publik/);
    visible = false;
    const denied = await worker.fetch(request(),env);
    assert.equal(denied.status,404);
    assert.doesNotMatch(await denied.text(), /Kabar publik/);
  }
});



test('fallback rate limit protects upstream from single-IP and rotating-IP floods', async t => {
  let minute = 1000000;
  t.mock.method(Date, 'now', () => minute * 60000);
  const fetch = t.mock.method(globalThis, 'fetch', async () => Response.json([]));
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',
    SUPABASE_PUBLISHABLE_KEY:'test'};
  const request = ip => worker.fetch(new Request(appSite + '/sitemap.xml',
    {headers:{'CF-Connecting-IP':ip}}),env);
  for (let i=0;i<90;i++) assert.equal((await request('192.0.2.1')).status,200);
  const blocked = await request('192.0.2.1');
  assert.equal(blocked.status,429);
  assert.equal(blocked.headers.get('Retry-After'),'60');
  assert.equal(fetch.mock.callCount(),90);
  // 510 other clients can use the shared capacity; the next is rejected before DB access.
  for(let i=0;i<510;i++) assert.equal((await request('2001:db8:'+(i+1).toString(16)+'::1')).status,200);
  assert.equal((await request('192.0.2.2')).status,429);
  assert.equal(fetch.mock.callCount(),600);
  minute++;
  assert.equal((await request('192.0.2.1')).status,200);
  assert.equal(fetch.mock.callCount(),601);
});

test('native rate limiter outage fails closed without a database request', async t => {
  const fetch = t.mock.method(globalThis, 'fetch', async () => Response.json([]));
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',
    SUPABASE_PUBLISHABLE_KEY:'test', FAM_PUBLIC_RATE_LIMIT:{
      limit:async()=>{throw new Error('temporarily unavailable');}
    }};
  const result=await worker.fetch(new Request(appSite+'/sitemap.xml',
    {headers:{'CF-Connecting-IP':'192.0.2.10'}}),env);
  assert.equal(result.status,503);
  assert.match(result.headers.get('X-Robots-Tag'),/noindex/);
  assert.equal(fetch.mock.callCount(),0);
});

const proofSecret = 'synthetic-quota-key-32-characters';
async function expectedProof(header, name, args) {
  const [stamp, signature] = header.split('.');
  assert.ok(Math.abs(Date.now() / 1000 - Number(stamp)) < 5);
  const { createHmac } = await import('node:crypto');
  assert.equal(signature, createHmac('sha256', proofSecret)
    .update(['fam-public-rpc-v1', name, args, stamp].join('\n')).digest('hex'));
}

test('every gated RPC carries a proof bound to its name and arguments', async t => {
  const id = '30000000-0000-4000-8000-000000000001';
  const calls = [];
  t.mock.method(globalThis, 'fetch', async (input, init) => {
    const name = new URL(input).pathname.split('/').pop();
    calls.push({name, proof: init.headers['x-fam-worker-proof']});
    if (name === 'fam_card_jpeg' || name === 'fam_photo_preview_id') return Response.json(null);
    return Response.json([]);
  });
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example',
    SUPABASE_PUBLISHABLE_KEY:'test', MEDIA_QUOTA_SECRET: proofSecret};
  const cases = [
    ['/sitemap.xml', 'fam_public_status_sitemap', ''],
    ['/thumbnail/' + id + '.jpg', 'fam_card_jpeg', id],
    ['/foto/1000000001', 'fam_photo_preview_id', '1000000001'],
    ['/post/' + id.toUpperCase(), 'fam_public_story', id + '|'],
  ];
  for (const [path, name, args] of cases) {
    calls.length = 0;
    await worker.fetch(new Request(appSite + path), env);
    assert.equal(calls[0].name, name);
    await expectedProof(calls[0].proof, name, args);
  }
  calls.length = 0;
  await worker.fetch(new Request(appSite + '/someuser/status/1000000001'), env);
  assert.deepEqual(calls.map(c => c.name), ['fam_public_story', 'fam_photo_preview_id']);
  await expectedProof(calls[0].proof, 'fam_public_story', '|1000000001');
  await expectedProof(calls[1].proof, 'fam_photo_preview_id', '1000000001');
});

test('a database refusal of the proof becomes a temporary 503, never a 404', async t => {
  t.mock.method(globalThis, 'fetch', async () => Response.json({code:'42501'}, {status:401}));
  t.mock.method(console, 'warn', () => {});
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example', SUPABASE_PUBLISHABLE_KEY:'test'};
  for (const path of ['/sitemap.xml', '/someuser/status/1000000001']) {
    assert.equal((await worker.fetch(new Request(appSite + path), env)).status, 503);
  }
});

test('rotating IPv6 addresses inside one /64 share a bucket', async t => {
  t.mock.method(Date, 'now', () => 2000000 * 60000);
  const fetch = t.mock.method(globalThis, 'fetch', async () => Response.json([]));
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example', SUPABASE_PUBLISHABLE_KEY:'test'};
  const request = ip => worker.fetch(new Request(appSite + '/sitemap.xml',
    {headers:{'CF-Connecting-IP':ip}}), env);
  for (let i = 1; i <= 90; i++) assert.equal((await request('2001:db8:aa:bb::' + i.toString(16))).status, 200);
  assert.equal((await request('2001:0db8:00aa:00bb:ffff:ffff:ffff:ffff')).status, 429);
  assert.equal(fetch.mock.callCount(), 90);
  assert.equal((await request('2001:db8:aa:bc::1')).status, 200);
});

test('the native limiter cannot bypass the per-isolate ceiling', async t => {
  t.mock.method(Date, 'now', () => 3000000 * 60000);
  const fetch = t.mock.method(globalThis, 'fetch', async () => Response.json([]));
  const env = {FAM_PUBLIC_SHARING:'true', SUPABASE_URL:'https://database.example', SUPABASE_PUBLISHABLE_KEY:'test',
    FAM_PUBLIC_RATE_LIMIT:{limit: async () => ({success:true})}};
  const statuses = await Promise.all(Array.from({length: 700}, (_, i) =>
    worker.fetch(new Request(appSite + '/sitemap.xml',
      {headers:{'CF-Connecting-IP': `10.1.${i >> 8}.${i & 255}`}}), env).then(r => r.status)));
  assert.equal(statuses.filter(s => s === 200).length, 600);
  assert.equal(statuses.filter(s => s === 429).length, 100);
  assert.equal(fetch.mock.callCount(), 600);
});
