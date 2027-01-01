import assert from 'node:assert/strict';
import { test } from 'node:test';
import { withPhotoMedia } from './media-worker.mjs';

const id = '30000000-0000-0000-0000-000000000001';
const privateId = '30000000-0000-0000-0000-000000000002';
const site = 'https://fam-media-api.mukhulwigati.workers.dev';
const appSite = 'https://famedia.web.id';
const brandCard = appSite + '/images/fam_social_card_v4.jpg';
const aboutPage = appSite + '/tentang/';
function assertGenericCard(html) {
  assert.ok(html.includes(`property="og:image" content="${brandCard}"`));
  assert.ok(html.includes(`property="og:image:secure_url" content="${brandCard}"`));
  assert.ok(html.includes('property="og:image:type" content="image/jpeg"'));
  assert.ok(html.includes('property="og:image:width" content="1200"'));
  assert.ok(html.includes('property="og:image:height" content="630"'));
  assert.ok(html.includes('property="og:image:alt" content="Logo FAM FAALUJA"'));
  assert.ok(html.includes(`name="twitter:image" content="${brandCard}"`));
  assert.ok(html.includes('name="twitter:image:alt" content="Logo FAM FAALUJA"'));
}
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
    assert.doesNotMatch(html, /og:image:width|og:image:height/);
    assert.ok(!html.includes(brandCard));
    assert.ok(html.includes(`?status=${status}&amp;join=1`));
    assert.ok(html.includes('application/ld+json'));
    assert.match(html, /12 Suka/);
    assert.match(html, /3 Balasan/);
    assert.match(html, /2 Repost\/kutipan/);
    assert.match(html, /1\.500 Tayangan/);
    assert.ok(html.includes('readonly value="' + appSite + '/' + handle + '/status/' + status + '"'));
    assert.ok(html.includes('https://wa.me/?text='));
    assert.ok(html.includes('<a href="' + aboutPage + '">Tentang FAMEDIA</a>'));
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
  assert.equal(image.headers.get('X-Robots-Tag'), 'index');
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
  assert.deepEqual((await (await request('/sitemap.xml')).text()).match(/<loc>[^<]+<\/loc>/g), ['<loc>' + appSite + '/</loc>', '<loc>' + aboutPage + '</loc>']);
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
  const paths = ['/', '/tentang/', '/tentang/tentang.css', '/?post=' + id, '/main.dart.js', '/assets/images/fam_logo.png',
    '/images/fam_social_card_v3.jpg', '/images/fam_social_card_v4.jpg', '/.well-known/assetlinks.json'];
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
  assert.equal(body.match(/<loc>/g).length, 3);
  assert.ok(body.includes('<loc>' + aboutPage + '</loc>'));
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
  assert.deepEqual((await revoked.text()).match(/<loc>[^<]+<\/loc>/g), ['<loc>' + appSite + '/</loc>', '<loc>' + aboutPage + '</loc>']);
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
    assert.doesNotMatch(html, /og:image:width|og:image:height/);
    assert.ok(!html.includes(brandCard));
    assert.ok(html.includes('href="' + appSite + '/?status=' + status + '"'));
  }
  approved = false;
  for (const userAgent of ['WhatsApp/2.26', 'facebookexternalhit/1.1']) {
    const denied = await worker.fetch(new Request(appSite + '/foto/' + status, {
      headers: {'User-Agent': userAgent},
    }), env);
    assert.match(denied.headers.get('X-Robots-Tag'), /noindex/);
    const html = await denied.text();
    assertGenericCard(html);
    assert.ok(!html.includes(id));
    assert.match(html, /Postingan khusus anggota FAM/);
    assert.doesNotMatch(html, /og:type" content="article|share-media|\/thumbnail\//);
  }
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

test('public text-only posts use the opaque generic card for social crawlers', async t => {
  t.mock.method(globalThis, 'fetch', async url => {
    assert.equal(url.pathname, '/rest/v1/rpc/fam_public_story');
    return Response.json([{id, status_id: status, mention_handle: handle,
      body:'Kabar publik', photo_attached:false}]);
  });
  const env = { FAM_PUBLIC_SHARING: 'true', SUPABASE_URL: 'https://database.example', SUPABASE_PUBLISHABLE_KEY: 'test' };
  for (const userAgent of ['WhatsApp/2.26', 'facebookexternalhit/1.1']) {
    const req = new Request(appSite + '/' + handle + '/status/' + status, {
      headers: {'User-Agent': userAgent},
    });
    const response = await worker.fetch(req, env);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('X-Robots-Tag'), 'index, follow');
    assertGenericCard(await response.text());
  }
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
    assert.ok(html.includes('Tonton di YouTube') && !html.includes(brandCard));
    assert.doesNotMatch(html, /og:image:width|og:image:height/);
    assert.ok(html.includes('https://www.youtube-nocookie.com/embed/HMfj3Zba-2A'));
    assert.ok(html.includes('loading="lazy"'));
  }
  for (const url of ['youtube.com.invalid/watch?v=HMfj3Zba-2A','evil@youtube.com/watch?v=HMfj3Zba-2A','youtu.be/short']) {
    body='https://' + url;
    assertGenericCard(await page());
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


test('website card reads only a public post, HTTPS metadata, validated raster, no viewer credentials', async t => {
  let visible = true;
  let body = 'https://radio-public.example.org';
  let calls = [];
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==','base64');
  const env = { FAM_PUBLIC_SHARING:'true',SUPABASE_URL:'https://db.example.org',SUPABASE_PUBLISHABLE_KEY:'synthetic-public-key' };
  const memory = new Map();
  const previousCaches = globalThis.caches;
  Object.defineProperty(globalThis,'caches',{configurable:true,value:{default:{
    match: async entry => memory.get(entry.url)?.clone(),
    put: async (entry,value) => memory.set(entry.url,value.clone()),
  }}});
  t.after(()=>Object.defineProperty(globalThis,'caches',{configurable:true,value:previousCaches}));
  t.mock.method(globalThis,'fetch',async (target,options) => {
    const url = new URL(target);
    calls.push(url.href);
    assert.equal(options.redirect,'manual');
    if (url.hostname === 'db.example.org') {
      assert.deepEqual(JSON.parse(options.body),{post_id:id});
      return Response.json(visible?[{id,body,photo_attached:false}]:[]);
    }
    assert.equal(options.headers.Authorization,undefined);
    assert.equal(options.headers.Cookie,undefined);
    assert.equal(options.headers.Referer,undefined);
    assert.equal(options.headers.apikey,undefined);
    if (url.href === 'https://radio-public.example.org/') return new Response(null,{status:301,
      headers:{Location:'https://www.radio-public.example.org/'}});
    if (url.href === 'https://www.radio-public.example.org/') {
      return new Response('<html><head><meta content="Radio &amp; kajian" property="og:title"><meta property="og:image" content="/kartu/home"></head></html>',
        {headers:{'Content-Type':'text/html; charset=utf-8'}});
    }
    assert.equal(url.href,'https://www.radio-public.example.org/kartu/home');
    return new Response(png,{headers:{'Content-Type':'image/png'}});
  });
  const get = () => worker.fetch(new Request(site+'/link-preview/'+id,{headers:{Authorization:'Bearer never-forward',Cookie:'private=ignored'}}),env);
  const response = await get();
  assert.equal(response.status,200);
  assert.equal(response.headers.get('cache-control'),'private, no-store');
  assert.equal(response.headers.get('access-control-allow-origin'),appSite);
  const cold = await response.text();
  const card = JSON.parse(cold);
  assert.deepEqual(card,{url:'https://radio-public.example.org/',host:'radio-public.example.org',title:'Radio & kajian',image:png.toString('base64')});
  assert.equal(calls.length,4);
  const warm = await (await get()).text();
  assert.equal(Buffer.byteLength(warm),Buffer.byteLength(cold),'edge cache saves external calls, not viewer response bytes');
  assert.equal(calls.length,5,'cached card still checks post is public, no publisher re-fetch');
  visible = false;
  assert.equal((await get()).status,404);
  assert.equal(calls.length,6,'revoked post does not use cached metadata');
  visible = true;
  body = 'https://radio-public.example.org/reset?token=secret';
  assert.equal((await get()).status,404);
  assert.equal(calls.length,7,'sensitive URL not fetched');
  body = 'https://127.0.0.1/ https://supabase.co/auth';
  assert.equal((await get()).status,404);
  assert.equal(calls.length,8,'IP/backend rejected');
  const blocked = await worker.fetch(new Request(site+'/link-preview/'+id),{...env,MEDIA_QUOTA_MODE:'limited'});
  assert.equal(blocked.status,404);
  assert.equal(calls.length,8,'quota mode skips all requests');
});

test('website card fails closed on cross-domain redirect, disallows active images and ignores arbitrary URL query', async t => {
  let body = 'https://redirect.example.org/';
  let calls = [];
  const env = {FAM_PUBLIC_SHARING:'true',SUPABASE_URL:'https://db.example.org',SUPABASE_PUBLISHABLE_KEY:'synthetic-public-key'};
  t.mock.method(globalThis,'fetch',async (target,options) => {
    const url = new URL(target); calls.push(url.href);
    if (url.hostname === 'db.example.org') return Response.json([{id,body,photo_attached:false}]);
    if (url.hostname === 'redirect.example.org') return new Response(null,{status:302,headers:{Location:'https://evil.example.org/'}});
    if (url.hostname === 'card.example.org') return new Response('<head><meta property="og:title" content="Situs baik"><meta property="og:image" content="https://images.example.org/a.svg"></head>',{headers:{'Content-Type':'text/html'}});
    if (url.hostname === 'images.example.org') return new Response('<svg/>',{headers:{'Content-Type':'image/svg+xml'}});
    assert.fail('unapproved outbound host '+url.hostname);
  });
  const get = () => worker.fetch(new Request(site+'/link-preview/'+id+'?url=https://evil.example.org'),env);
  assert.equal((await get()).status,404);
  assert.ok(!calls.some(x => x.includes('evil.example.org')));
  body = 'https://card.example.org/';
  const response=await get(); assert.equal(response.status,200);
  const card=await response.json(); assert.equal(card.title,'Situs baik'); assert.ok(!card.image);
});
