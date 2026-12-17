import { mediaQuotaMode } from './media.mjs';

const appSite = 'https://famedia.web.id';
const site = 'https://fam-media-api.mukhulwigati.workers.dev';
const brand = 'FAMEDIA';
const logo = appSite + '/images/fam_logo_social_v2.png';
const uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const postPath = new RegExp(`^/post/(?:[a-z0-9-]{1,90}/)?(${uuid})/?$`, 'i');
const statusPath = /^\/([a-z0-9_]{3,30})\/status\/([0-9]{1,19})\/?$/;
const imagePath = new RegExp(`^/share-media/(${uuid})$`, 'i');
const thumbnail = id => appSite + '/thumbnail/' + id + '.jpg';
const thumbPath = new RegExp('^/thumbnail/(' + uuid + ')\\.jpg$');
const safeTypes = new Set(['image/jpeg', 'image/png', 'image/webp']);
const privateRobots = 'noindex, nofollow, noarchive, nosnippet';

function escape(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
}

async function rpc(env, name, parameters, signal) {
  const database = new URL(env.SUPABASE_URL);
  if (database.protocol !== 'https:' || !env.SUPABASE_PUBLISHABLE_KEY) throw new Error('invalid backend');
  const endpoint = new URL('/rest/v1/rpc/' + name, database);
  if (name === 'fam_public_status_sitemap') {
    endpoint.searchParams.set('select', 'status_id,mention_handle');
  }
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: {
      apikey: env.SUPABASE_PUBLISHABLE_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(parameters),
    // Older Workers compatibility dates reject redirect:'error' before sending fetch.
    // Manual redirect handling never follows a redirect; !response.ok rejects all 3xx.
    redirect: 'manual',
    signal,
  });
  if (!response.ok) {
    const detail = await response.json().catch(() => null);
    const code = typeof detail?.code === 'string' && /^(?:PGRST[0-9]{3}|[0-9A-Z]{5})$/.test(detail.code) ? detail.code : 'unknown';
    console.warn('public_rpc_failed', name, response.status, code);
    throw new Error('public lookup unavailable');
  }
  return response.json();
}

function reply(request, status, body, contentType, robots = privateRobots, extra = {}) {
  return new Response(request.method === 'HEAD' ? null : body, {
    status,
    headers: {
      'Content-Type': contentType,
      'Cache-Control': 'private, no-store',
      'X-Robots-Tag': robots,
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'Content-Security-Policy': "default-src 'none'; img-src 'self' https://famedia.web.id https://fam-media-api.mukhulwigati.workers.dev https://i.ytimg.com; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
      ...extra,
    },
  });
}

function appUrl(id, join = false, status = null) {
  const target = new URL(appSite);
  if (id) target.searchParams.set('post', id);
  else if (status && /^[0-9]{1,19}$/.test(status)) target.searchParams.set('status', status);
  if (join) target.searchParams.set('join', '1');
  return escape(target.href);
}

function shell(title, head, main) {
  return `<!doctype html><html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escape(title)}</title>${head}
<style>
:root{color-scheme:light;font-family:system-ui,sans-serif;color:#183a32;background:#f3f7f5}
body{margin:0}header,main{max-width:42rem;margin:auto;padding:1.25rem}
header a{font-size:1.15rem;text-decoration:none;color:#17644d;font-weight:750}
article,aside{border:1px solid #dce9e2;background:#fff;border-radius:.7rem;padding:clamp(1rem,4vw,2rem);margin-bottom:1rem}
h1{line-height:1.2;overflow-wrap:anywhere;margin:.4rem 0 1rem}
p{line-height:1.6}article p{white-space:pre-wrap;overflow-wrap:anywhere}
img{display:block;width:100%;height:auto;border-radius:.55rem}time{color:#526a61}
.links{display:flex;flex-wrap:wrap;gap:.6rem}.links a{background:#17644d;color:#fff;padding:.65rem .9rem;
border-radius:.4rem;font-weight:650;text-decoration:none}.links a+a{background:#e9f3ee;color:#184f40}
a:focus-visible{outline:3px solid #965e03;outline-offset:3px}
</style></head><body><header><a href="${appSite}/">${brand}</a></header><main>${main}</main></body></html>`;
}

function callToAction(id, status = null) {
  return `<aside aria-label="Komunitas alumni FAM"><strong>Terhubung dengan alumni FAM</strong>
<p>Daftar sebagai anggota FAM untuk berinteraksi di komunitas.</p>
<div class="links"><a href="${appUrl(id, true, status)}">Daftar anggota FAM</a>
<a href="${appUrl(id, false, status)}">Masuk untuk membuka postingan</a></div></aside>`;
}

function unavailable(request, id, status = 404) {
  const heading = status === 503 ? 'Postingan sementara tidak tersedia' : 'Postingan tidak tersedia untuk umum';
  return reply(request, status, shell(`${heading} · ${brand}`,
    `<meta name="robots" content="${privateRobots}">`,
    `<article><h1>${heading}</h1></article>${callToAction(id, statusPath.exec(new URL(request.url).pathname)?.[2])}`), 'text/html; charset=utf-8',
    privateRobots, status === 503 ? { 'Retry-After': '60' } : {});
}

function short(value, length) {
  const characters = Array.from(value);
  return characters.length <= length ? value : characters.slice(0, length - 1).join('') + '…';
}

function numericUrl(post) {
  const handle = post.mention_handle;
  const status = post.status_id;
  if (typeof handle === 'string' && /^[a-z0-9_]{3,30}$/.test(handle) &&
      typeof status === 'string' && /^[1-9][0-9]{0,18}$/.test(status) &&
      (status.length < 19 || status <= '9223372036854775807')) {
    return appSite + '/' + handle + '/status/' + status;
  }
  return null;
}

function canonicalPost(post, id) {
  return numericUrl(post) ?? site + '/post/' + id;
}

async function sitemapResponse(request, rows) {
  // Recheck public visibility even for conditional requests. Never cache at the edge.
  const urls = new Set();
  for (const row of rows) {
    const link = row && numericUrl(row);
    if (link) urls.add(link);
  }
  const entries = Array.from(urls, url => `<url><loc>${escape(url)}</loc></url>`).join('');
  const xml = '<?xml version="1.0" encoding="UTF-8"?>' +
    `<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${entries}</urlset>`;
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(xml));
  const tag = '"' + Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, '0')).join('') + '"';
  const matches = (request.headers.get('If-None-Match') ?? '').split(',')
    .some(value => value.trim().replace(/^W\//, '') === tag);
  return reply(request, matches ? 304 : 200, matches ? null : xml,
    'application/xml; charset=utf-8', 'noindex',
    { ETag: tag, 'Cache-Control': 'private, no-cache, must-revalidate' });
}

// Match the video links accepted by lib/fam_youtube.dart. Never fetch a user-supplied host.
function youtubeVideo(body) {
  for (const match of body.matchAll(/https:\/\/[^\s<>"']+/gi)) {
    const raw = match[0].replace(/[.,;!?)\]]+$/, '');
    let url;
    try { url = new URL(raw); } catch { continue; }
    if (url.username || url.password || url.port || raw.includes('\\')) continue;
    const parts = url.pathname.slice(1).split('/');
    let key;
    if (url.hostname === 'youtu.be' && parts.length === 1) key = parts[0];
    else if (['youtube.com','www.youtube.com','m.youtube.com','music.youtube.com'].includes(url.hostname)) {
      if (url.pathname === '/watch') key = url.searchParams.get('v');
      else if (parts.length === 2 && ['shorts','live','embed'].includes(parts[0])) key = parts[1];
    }
    if (key && /^[a-zA-Z0-9_-]{11}$/.test(key)) return {key, raw};
  }
  return null;
}

function publicPage(request, id, post) {
  const body = post.body.trim();
  const video = !post.photo_attached && youtubeVideo(body);
  const caption = video ? body.replace(video.raw, '').trim() : body;
  const [first, ...rest] = (caption || (video ? 'Video YouTube' : '')).split('\n');
  const title = short(first.trim() || 'Postingan alumni', 85);
  const compact = first.trim() === title;
  const heading = compact ? title : 'Postingan alumni';
  const text = compact ? rest.join('\n').trim() : caption;
  const description = short((caption || (video ? 'Tonton video yang dibagikan anggota FAM.' : '')).replace(/\s+/g, ' '), 180);
  const canonical = canonicalPost(post, id);
  const image = post.photo_attached ? site + '/share-media/' + id : video ? 'https://i.ytimg.com/vi/' + video.key + '/hqdefault.jpg' : logo;
  const date = new Date(post.created_at);
  const published = Number.isNaN(date.valueOf()) ? null : date.toISOString();
  const structured = JSON.stringify({
    '@context': 'https://schema.org', '@type': 'SocialMediaPosting',
    headline: title, description, image, url: canonical, inLanguage: 'id-ID',
    ...(numericUrl(post) ? { author: { '@type': 'Person', name: '@' + post.mention_handle } } : {}),
    ...(published ? { datePublished: published } : {}),
    publisher: { '@type': 'Organization', name: brand, url: appSite },
  }).replace(/</g, '\\u003c');
  const properties = {
    'og:type': 'article', 'og:locale': 'id_ID', 'og:site_name': brand,
    'og:title': title, 'og:description': description, 'og:url': canonical,
    'og:image': post.photo_attached ? thumbnail(id) : image, 'og:image:secure_url': post.photo_attached ? thumbnail(id) : image,
    ...(post.photo_attached || video ? { 'og:image:type': 'image/jpeg' } : {}), 'og:image:alt': title,
  };
  const twitter = {
    'twitter:card': 'summary_large_image', 'twitter:title': title,
    'twitter:description': description, 'twitter:image': image, 'twitter:image:alt': title,
  };
  const head = `<meta name="robots" content="index, follow"><meta name="description" content="${escape(description)}">
<link rel="canonical" href="${canonical}">
${Object.entries(properties).map(([name, value]) => `<meta property="${name}" content="${escape(value)}">`).join('\n')}
${Object.entries(twitter).map(([name, value]) => `<meta name="${name}" content="${escape(value)}">`).join('\n')}
<script type="application/ld+json">${structured}</script>`;
  const dateLabel = published ? new Intl.DateTimeFormat('id-ID', {
    dateStyle: 'long', timeZone: 'Asia/Jakarta',
  }).format(date) : '';
  return reply(request, 200, shell(`${title} · ${brand}`, head, `<article>
${published ? `<time datetime="${published}">${dateLabel}</time>` : ''}
<h1>${escape(heading)}</h1>${text ? `<p>${escape(text)}</p>` : ''}
${post.photo_attached ? `<img src="${image}" alt="Foto postingan" decoding="async">` : ''}
${video ? `<a href="https://www.youtube.com/watch?v=${video.key}" rel="noreferrer noopener"><img src="${image}" alt="Thumbnail video YouTube" decoding="async">Tonton di YouTube</a>` : ''}
</article>${callToAction(numericUrl(post) ? null : id, post.status_id)}`), 'text/html; charset=utf-8', 'index, follow');
}

async function serveImage(request, env, id, signal) {
  if (mediaQuotaMode(env) === 'maintenance' || !env.MEDIA_BUCKET ||
      typeof env.MEDIA_QUOTA_SECRET !== 'string' || env.MEDIA_QUOTA_SECRET.length < 32) {
    return reply(request, 503, null, 'text/plain; charset=utf-8');
  }
  const sent_at = Math.floor(Date.now() / 1000);
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', encoder.encode(env.MEDIA_QUOTA_SECRET), {
    name: 'HMAC', hash: 'SHA-256',
  }, false, ['sign']);
  const bytes = await crypto.subtle.sign('HMAC', key, encoder.encode(`fam-r2-public-photo-v1\n${id}\n${sent_at}`));
  const signature = Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, '0')).join('');
  if (await rpc(env, 'fam_reserve_public_photo', { post_id: id, sent_at, signature }, signal) !== true) {
    return reply(request, 404, null, 'text/plain; charset=utf-8');
  }
  const r2Key = `posts/${id}/photo`;
  const photo = request.method === 'HEAD' ? await env.MEDIA_BUCKET.head(r2Key) : await env.MEDIA_BUCKET.get(r2Key);
  const contentType = photo?.httpMetadata?.contentType;
  if (!safeTypes.has(contentType)) return reply(request, 404, null, 'text/plain; charset=utf-8');
  return reply(request, 200, photo.body, contentType, 'noindex', { 'Content-Length': String(photo.size) });
}

export async function handlePublicSharing(request, env) {
  const url = new URL(request.url);
  if (url.origin !== site && url.origin !== appSite) return null;
  const thumb = thumbPath.exec(url.pathname);
  if (url.origin === appSite && thumb) {
    if (env.FAM_PUBLIC_SHARING !== 'true' || !['GET','HEAD'].includes(request.method)) return reply(request,404,null,'text/plain');
    if (mediaQuotaMode(env) === 'maintenance') return reply(request,503,null,'text/plain');
    try {
      const cached = await rpc(env, 'fam_card_jpeg', {target: thumb[1]}, AbortSignal.timeout(4000));
      if (!cached) return reply(request,404,null,'text/plain');
      let bytes;
      if (cached === 'miss') {
        const endpoint = new URL('/functions/v1/fam-photo-card/' + thumb[1] + '.jpg', env.SUPABASE_URL);
        const response = await fetch(endpoint, {method: 'GET', redirect: 'manual', signal: AbortSignal.timeout(9000)});
        if (response.status !== 200 || response.headers.get('content-type') !== 'image/jpeg') {
          return reply(request,404,null,'text/plain');
        }
        bytes = new Uint8Array(await response.arrayBuffer());
      } else {
        if (typeof cached !== 'string' || cached.length > 68000) throw new Error('invalid thumbnail');
        bytes = Uint8Array.from(atob(cached.replace(/\s/g, '')), ch => ch.charCodeAt(0));
      }
      if (bytes[0] !== 255 || bytes[1] !== 216 || bytes[2] !== 255) return reply(request,404,null,'text/plain');
      const total = bytes.length;
      const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.get('Range') || '');
      if (range && request.method === 'GET') {
        const start = Number(range[1]);
        const end = range[2] ? Math.min(Number(range[2]), total - 1) : total - 1;
        if (start > end) return reply(request,416,null,'text/plain','noindex',{'Content-Range':'bytes */' + total});
        return reply(request,206,bytes.slice(start,end+1),'image/jpeg','noindex',{
          'Content-Range': 'bytes ' + start + '-' + end + '/' + total,
          'Content-Length':String(end-start+1), 'Accept-Ranges':'bytes'
        });
      }
      return reply(request,200,bytes,'image/jpeg','noindex',{'Content-Length':String(total),'Accept-Ranges':'bytes'});
    } catch { return reply(request,503,null,'text/plain'); }
  }
  const card = /^\/foto\/([1-9][0-9]{0,18})(?:\/wa)?\/?$/.exec(url.pathname);
  const legacy = url.pathname === '/' && /WhatsApp|facebookexternalhit|Facebot|meta-externalagent|TelegramBot|Twitterbot/i.test(request.headers.get('user-agent') || '')
    ? /^([1-9][0-9]{0,18})\/?$/.exec(url.searchParams.get('status') || '') : null;
  const preview = (card || legacy)?.[1];
  if (url.origin === appSite && preview && ['GET', 'HEAD'].includes(request.method)) {
    const canonical = appSite + '/foto/' + preview + '/wa';
    const login = appUrl(null, false, preview);
    let image = logo;
    if (env.FAM_PUBLIC_SHARING === 'true') {
      try {
        const id = await rpc(env, 'fam_photo_preview_id', { requested_status: preview }, AbortSignal.timeout(5000));
        if (typeof id === 'string' && new RegExp('^' + uuid + '$', 'i').test(id)) {
          image = thumbnail(id);
        }
      } catch { /* Never substitute the original post. */ }
    }
    if (legacy && image === logo) return null;
    const title = image === logo ? 'Postingan khusus anggota FAM' : 'Foto dari FAMEDIA';
    const robots = 'noindex, noarchive';
    const head = `<meta name="robots" content="${robots}">
<meta name="description" content="Masuk ke FAMEDIA untuk membaca postingan dan komentar.">
<link rel="canonical" href="${canonical}">
<meta property="og:site_name" content="FAMEDIA">
<meta property="og:locale" content="id_ID">
<meta property="og:type" content="website">
<meta property="og:title" content="${title}">
<meta property="og:description" content="Masuk ke FAMEDIA untuk membaca postingan dan komentar.">
<meta property="og:url" content="${canonical}">
<meta property="og:image" content="${image}">
<meta property="og:image:alt" content="${title}">
<meta property="og:image:secure_url" content="${image}">
${image === logo ? '' : '<meta property="og:image:type" content="image/jpeg">'}
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:image" content="${image}">`;
    const hasPhoto = image !== logo;
    const panel = hasPhoto ? `<img id="photo" src="${image}" alt="Foto postingan" fetchpriority="high">
<div class="tools"><button id="copy" hidden>Salin foto</button><button id="share" hidden>Bagikan foto</button>
<a href="${image}" download="FAMEDIA.jpg">Unduh foto</a><button id="link" hidden>Salin tautan</button></div>
<p class="note" id="note" role="status">Untuk WhatsApp, bagikan foto dan sertakan tautan sebagai keterangan.</p>` : '';
    const body = shell(title, head + `<style>
body{background:#f6f8f7}main{max-width:36rem;padding-top:0}
article{border-radius:16px;box-shadow:0 4px 18px #103a2808}
h1{font-size:1.25rem;letter-spacing:-.025em}img{border-radius:10px}
.tools{display:flex;gap:8px;flex-wrap:wrap;margin-top:16px}
.tools a,button{border:none;background:#ecf4f0;color:#15563e;border-radius:9px;padding:10px 12px;font:600 .84rem system-ui;text-decoration:none;cursor:pointer}
.tools a:hover,button:hover{background:#dcece3}.note{font-size:.85rem;color:#536961}
.access{border-top:1px solid #e4ebe7;margin-top:18px;padding-top:16px;font-size:.94rem}
.access a{color:#116044;font-weight:650}
</style>`, `<article><h1>${title}</h1>${panel}
<div class="access"><a href="${login}">Masuk ke FAMEDIA</a> untuk membaca postingan dan komentar.</div></article>
${hasPhoto ? '<script>' + photoActions + '</script>' : ''}`);
    return reply(request, 200, body, 'text/html; charset=utf-8', robots, hasPhoto ? {
      'Content-Security-Policy': "default-src 'none'; img-src 'self'; script-src 'sha256-UUkd1lLc3+bSLUI3mQTViC0pNtuJhRTPZm/wmQP2X8I='; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
    } : {});
  }
  // Main domain only intercepts public sharing paths; other requests stay with Pages.
  if (url.origin === appSite && !statusPath.test(url.pathname) && !postPath.test(url.pathname) && !imagePath.test(url.pathname) && !['/sitemap.xml', '/robots.txt'].includes(url.pathname)) return null;
  if (url.pathname === '/.well-known/assetlinks.json' && env.FAM_PUBLIC_SHARING === 'true') {
    const fingerprint = String(env.FAM_ANDROID_CERT_SHA256 ?? '').replaceAll(':', '').toUpperCase();
    if (!/^[A-F0-9]{64}$/.test(fingerprint)) return reply(request, 503, null, 'text/plain; charset=utf-8');
    if (!['GET', 'HEAD'].includes(request.method)) return reply(request, 405, null, 'text/plain; charset=utf-8');
    const association = [{
      relation: ['delegate_permission/common.handle_all_urls'],
      target: { namespace: 'android_app', package_name: 'id.alumniconnect.alumni_connect',
        sha256_cert_fingerprints: [fingerprint.match(/../g).join(':')] },
    }];
    return reply(request, 200, JSON.stringify(association), 'application/json; charset=utf-8');
  }
  if (url.pathname === '/robots.txt' && env.FAM_PUBLIC_SHARING === 'true') {
    if (!['GET', 'HEAD'].includes(request.method)) return reply(request, 405, null, 'text/plain; charset=utf-8');
    return reply(request, 200, `User-agent: *\nDisallow:\nSitemap: ${appSite}/sitemap.xml\n`, 'text/plain; charset=utf-8');
  }
  const postId = postPath.exec(url.pathname)?.[1]?.toLowerCase();
  const statusMatch = statusPath.exec(url.pathname);
  const imageId = imagePath.exec(url.pathname)?.[1]?.toLowerCase();
  const sitemap = url.pathname === '/sitemap.xml';
  if (!postId && !statusMatch && !imageId && !sitemap) {
    if (url.pathname.startsWith('/post/')) return unavailable(request);
    if (url.pathname.startsWith('/share-media/')) return reply(request, 404, null, 'text/plain; charset=utf-8');
    return null;
  }
  if (!['GET', 'HEAD'].includes(request.method)) {
    return reply(request, 405, null, 'text/plain; charset=utf-8', privateRobots, { Allow: 'GET, HEAD' });
  }
  if (env.FAM_PUBLIC_SHARING !== 'true') {
    return (postId || statusMatch) ? unavailable(request, postId, 503) : reply(request, 503, null, 'text/plain; charset=utf-8');
  }
  const signal = AbortSignal.timeout(5000);
  try {
    if (imageId) return await serveImage(request, env, imageId, signal);
    if (sitemap) {
      const rows = await rpc(env, 'fam_public_status_sitemap', {}, signal);
      return await sitemapResponse(request, rows);
    }
    const rows = statusMatch
      ? await rpc(env, 'fam_public_status', { requested_status: statusMatch[2] }, signal)
      : await rpc(env, 'fam_public_post', { post_id: postId }, signal);
    const post = rows[0];
    if (!post && statusMatch && url.origin === appSite) {
      const cardUrl = appSite + '/foto/' + statusMatch[2];
      const previewId = await rpc(env, 'fam_photo_preview_id', { requested_status: statusMatch[2] }, signal);
      if (previewId) return reply(request,302,null,'text/plain',privateRobots,{Location:cardUrl});
    }
    if (!post || typeof post.id !== 'string' || !postPath.test('/post/' + post.id) ||
        typeof post.body !== 'string' || (postId && post.id !== postId) ||
        (statusMatch && post.status_id !== statusMatch[2])) return unavailable(request, postId);
    if (statusMatch && canonicalPost(post, post.id) !== appSite + '/' + statusMatch[1] + '/status/' + statusMatch[2]) {
      const canonical = canonicalPost(post, post.id);
      if (!canonical.startsWith(appSite + '/')) return unavailable(request, postId);
      return reply(request, 302, null, 'text/plain; charset=utf-8', 'noindex', { Location: canonical });
    }
    return publicPage(request, post.id, post);
  } catch {
    return (postId || statusMatch) ? unavailable(request, postId, 503) : reply(request, 503, null, 'text/plain; charset=utf-8');
  }
}

// Keep the CSP digest in sync with these fixed controls (covered by test).
const photoActions = `const photo = document.querySelector('#photo');
const note = document.querySelector('#note');
const copy = document.querySelector('#copy');
const share = document.querySelector('#share');
const link = document.querySelector('link[rel=canonical]').href;
const notice = text => { note.textContent = text; };
function ready() {
  if (!photo.naturalWidth) {
    notice('Foto belum tersedia atau izinnya telah dicabut.');
    return;
  }
  const canvas = document.createElement('canvas');
  canvas.width = photo.naturalWidth;
  canvas.height = photo.naturalHeight;
  canvas.getContext('2d').drawImage(photo, 0, 0);
  if (navigator.clipboard?.write && window.ClipboardItem) {
    copy.hidden = false;
    copy.onclick = async () => {
      try {
        const png = new Promise((resolve, reject) => canvas.toBlob(b => b ? resolve(b) : reject(), 'image/png'));
        await navigator.clipboard.write([new ClipboardItem({'image/png':png})]);
        notice('Foto disalin. Tempel di WhatsApp, lalu tambahkan tautan sebagai keterangan.');
      } catch { notice('Tidak bisa menyalin. Pilih Unduh foto untuk melampirkannya di WhatsApp.'); }
    };
  }
  if (navigator.canShare && navigator.share) {
    canvas.toBlob(blob => {
      if (!blob) return;
      const data = {files:[new File([blob], 'FAMEDIA.jpg', {type:'image/jpeg'})],text:link};
      if (!navigator.canShare(data)) return;
      share.hidden = false;
      share.onclick = async () => {
        try { await navigator.share(data); }
        catch (e) { if (e.name !== 'AbortError') notice('Gunakan Unduh foto untuk melampirkan gambar.'); }
      };
    }, 'image/jpeg', .9);
  }
}
if (photo.complete) ready();
else { photo.onload = ready; photo.onerror = ready; }
if (navigator.clipboard?.writeText) {
  const urlButton = document.querySelector('#link');
  urlButton.hidden = false;
  urlButton.onclick = async () => {
    try { await navigator.clipboard.writeText(link); notice('Tautan disalin.'); }
    catch { notice('Salin tautan dari bilah alamat browser.'); }
  };
}`;
