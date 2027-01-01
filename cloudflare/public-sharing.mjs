import { mediaQuotaMode, validPhoto } from './media.mjs';

const appSite = 'https://famedia.web.id';
const site = 'https://fam-media-api.mukhulwigati.workers.dev';
const brand = 'FAMEDIA';
const aboutPage = appSite + '/tentang/';
const logo = appSite + '/images/fam_social_card_v4.jpg';
const logoDimensions = {'og:image:width': '1200', 'og:image:height': '630'};
const logoAlt = 'Logo FAM FAALUJA';
const uuid = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const postPath = new RegExp(`^/post/(?:[a-z0-9-]{1,90}/)?(${uuid})/?$`, 'i');
const statusPath = /^\/([a-z0-9_]{3,30})\/status\/([0-9]{1,19})\/?$/;
const linkPreviewPath = new RegExp('^/link-preview/(' + uuid + ')$');
const imagePath = new RegExp(`^/share-media/(${uuid})$`, 'i');
const thumbnail = id => appSite + '/thumbnail/' + id + '.jpg';
const thumbPath = new RegExp('^/thumbnail/(' + uuid + ')\\.jpg$');
const safeTypes = new Set(['image/jpeg', 'image/png', 'image/webp']);
const privateRobots = 'noindex, nofollow, noarchive, nosnippet';

// No paid storage or per-request database writes. The optional Cloudflare
// binding is preferred; the bounded per-isolate fallback is best-effort only.
const localLimits = new Map();
async function publicRateAllowed(request, env) {
  const ip = request.headers.get('CF-Connecting-IP');
  if (!ip) return true; // Local/staging tests; Cloudflare populates this header.
  if (env.FAM_PUBLIC_RATE_LIMIT) {
    return (await env.FAM_PUBLIC_RATE_LIMIT.limit({key: ip})).success === true;
  }
  const minute = Math.floor(Date.now() / 60000);
  let entry = localLimits.get(ip);
  if (!entry || entry.minute !== minute) {
    if (localLimits.size >= 4096) {
      for (const [key, value] of localLimits) {
        if (value.minute !== minute) localLimits.delete(key);
      }
      if (localLimits.size >= 4096 && !localLimits.has(ip)) return false;
    }
    entry = {minute, count: 0};
    localLimits.set(ip, entry);
  }
  return ++entry.count <= 90;
}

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
      'Content-Security-Policy': "default-src 'none'; img-src 'self' https://famedia.web.id https://fam-media-api.mukhulwigati.workers.dev https://i.ytimg.com; style-src 'unsafe-inline'; frame-src https://www.youtube-nocookie.com; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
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
iframe{display:block;width:100%;aspect-ratio:16/9;border:0;border-radius:.55rem} .metrics{display:flex;flex-wrap:wrap;gap:.8rem;color:#526a61;font-size:.9rem} .share-url{width:100%;box-sizing:border-box;padding:.5rem;margin:.5rem 0} p{line-height:1.6}article p{white-space:pre-wrap;overflow-wrap:anywhere}
img{display:block;width:100%;height:auto;border-radius:.55rem}time{color:#526a61}
.links{display:flex;flex-wrap:wrap;gap:.6rem}.links a{background:#17644d;color:#fff;padding:.65rem .9rem;
border-radius:.4rem;font-weight:650;text-decoration:none}.links a+a{background:#e9f3ee;color:#184f40}
a:focus-visible{outline:3px solid #965e03;outline-offset:3px}
</style></head><body><header><a href="${appSite}/">${brand}</a></header><main>${main}</main></body></html>`;
}

function callToAction(id, status = null) {
  return `<aside aria-label="Komunitas Alumni Almuttaqin"><strong>Terhubung dengan Alumni Almuttaqin</strong>
<p>Hanya anggota FAM yang telah disetujui dapat melihat komentar, menyukai, membalas, atau membuat postingan.</p>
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
  const urls = new Set([appSite + '/', aboutPage]);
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

// Only public video IDs reach YouTube. Never send the caption, post URL or member data.
// The Cache API is local to each Cloudflare location; a miss needs one oEmbed request.
async function videoTitle(key) {
  const cache = globalThis.caches?.default;
  const entry = new Request(appSite + '/.internal/youtube-title-v1/' + key);
  try {
    const hit = await cache?.match(entry);
    if (hit) return await hit.text();
  } catch { /* Cache failures must not prevent rendering. */ }

  let title = '';
  try {
    const endpoint = new URL('https://www.youtube.com/oembed');
    endpoint.searchParams.set('url', 'https://www.youtube.com/watch?v=' + key);
    endpoint.searchParams.set('format', 'json');
    const response = await fetch(endpoint, {
      headers: { Accept: 'application/json' }, redirect: 'manual',
      signal: AbortSignal.timeout(2200),
    });
    if (response.ok && Number(response.headers.get('content-length')) <= 16384) {
      const data = await response.json();
      if (typeof data?.title === 'string' && data.title.length <= 512) {
        title = data.title.replace(/\s+/g, ' ').trim();
      }
    }
  } catch { /* Caption remains usable if the video is unavailable. */ }
  try {
    await cache?.put(entry, new Response(title, {
      headers: { 'Cache-Control': 'public, max-age=' + (title ? 86400 : 300) },
    }));
  } catch { /* Return the fresh title even when caching is unavailable. */ }
  return title;
}

// General web cards are generated only from an already-public post. No URL
// parameter, member token, draft, private post, cookie or referrer reaches an
// external publisher. The deployed Workers runtime also blocks private IPs.
const previewHtmlLimit = 256 * 1024;
const previewImageLimit = 384 * 1024;
const previewCacheSeconds = 21600;
const previewBlocked = new Set(['famedia.web.id','fam-media-api.mukhulwigati.workers.dev',
  'youtu.be','youtube.com','www.youtube.com','m.youtube.com','music.youtube.com']);
function previewUrl(raw, base) {
  if (typeof raw !== 'string' || raw.length > 2048 || /[\s\\]/.test(raw)) return null;
  let url;
  try { url = new URL(raw, base); } catch { return null; }
  const host = url.hostname;
  if (url.protocol !== 'https:' || url.username || url.password || url.port || url.search || url.hash ||
      host.length > 253 || !/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(host) ||
      /.(?:local|localhost|internal|invalid|test|example|onion)$/.test(host) ||
      previewBlocked.has(host) || host.endsWith('.famedia.web.id') ||
      /(?:^|\.)(?:supabase\.co|workers\.dev|pages\.dev)$/.test(host)) return null;
  // Never auto-fetch obvious sign-in, checkout, recovery or tokenized paths.
  let path;
  try { path = decodeURIComponent(url.pathname); } catch { return null; }
  if (/(?:^|\/)(?:auth|login|signin|sign-in|oauth|callback|reset|recover|password|verify|activate|invite|checkout|payment|token|admin)(?:\/|$)/i.test(path)
      || /[\x00-\x20\\?#]/.test(path) || /[A-Za-z0-9_-]{64,}/.test(path)) return null;
  return url;
}
export function publicLinkInBody(body) {
  for (const match of String(body).matchAll(/https:\/\/[^\s<>"']+/gi)) {
    const url = previewUrl(match[0].replace(/[.,;!?)\]]+$/, ''));
    if (url) return url;
  }
  return null;
}
const samePublisher = (a,b) => a.hostname.replace(/^www\./,'') === b.hostname.replace(/^www\./,'');
async function previewFetch(url, signal, image = false) {
  let target = url;
  for (let redirects = 0; redirects <= 2; redirects++) {
    const response = await fetch(target, { method:'GET', redirect:'manual', signal,
      headers:{Accept:image ? 'image/jpeg,image/png,image/webp' : 'text/html,application/xhtml+xml',
        'User-Agent':'FAMEDIA-LinkPreview/1.0'} });
    if ([301,302,303,307,308].includes(response.status)) {
      const next = previewUrl(response.headers.get('location'), target);
      await response.body?.cancel().catch(() => {});
      if (!next || !samePublisher(url,next)) return null;
      target = next;
      continue;
    }
    if (!response.ok) { await response.body?.cancel().catch(() => {}); return null; }
    return {response, target};
  }
  return null;
}
async function previewRead(response, limit, partial = false) {
  const reader = response.body?.getReader();
  if (!reader) return null;
  const chunks = []; let size = 0;
  try {
    for (;;) {
      const {done,value} = await reader.read();
      if (done) break;
      if (size + value.length > limit) {
        if (!partial) { await reader.cancel(); return null; }
        chunks.push(value.subarray(0, limit-size)); size = limit;
        await reader.cancel(); break;
      }
      chunks.push(value); size += value.length;
      if (partial && size === limit) { await reader.cancel(); break; }
    }
  } finally { reader.releaseLock(); }
  const bytes = new Uint8Array(size); let pos = 0;
  for (const chunk of chunks) { bytes.set(chunk,pos); pos += chunk.length; }
  return bytes;
}
function unescapePreview(value) {
  return String(value).replace(/&(#x[0-9a-f]{1,6}|#\d{1,7}|amp|quot|apos|lt|gt|nbsp);/gi, (all, entity) => {
    if (entity.startsWith('#')) {
      const number = entity[1].toLowerCase() === 'x' ? parseInt(entity.slice(2),16) : Number(entity.slice(1));
      return number > 0 && number <= 0x10ffff && !(number >= 0xd800 && number <= 0xdfff) ? String.fromCodePoint(number) : '';
    }
    return ({amp:'&',quot:'"',apos:"'",lt:'<',gt:'>',nbsp:' '})[entity.toLowerCase()] ?? all;
  });
}
function previewText(value,max) {
  return short(unescapePreview(value).replace(/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/g,' ')
      .replace(/\s+/g,' ').trim(),max);
}
function metaForPreview(html) {
  // Extract metadata only from the bounded head; never execute HTML or accept
  // attributes as markup. Quoted values may appear in either attribute order.
  let head = html.split(/<\/head\s*>|<body\b/i, 1)[0];
  head = head.replace(/<!--[\s\S]*?-->/g,'').replace(/<script\b[^>]*>[\s\S]*?<\/script\s*>/gi,'');
  const meta = new Map();
  for (const tag of head.matchAll(/<meta\b[^<>]{0,4096}>/gi)) {
    const attrs = {};
    for (const attr of tag[0].matchAll(/([a-zA-Z_:][a-zA-Z0-9_:-]*)\s*=\s*(?:"([^"]{0,2048})"|'([^']{0,2048})'|([^\s"'<>]{1,2048}))/g)) {
      attrs[attr[1].toLowerCase()] ??= attr[2] ?? attr[3] ?? attr[4];
    }
    const key = (attrs.property || attrs.name || '').toLowerCase();
    if (key && attrs.content && !meta.has(key)) meta.set(key,attrs.content);
  }
  return {
    title:previewText(meta.get('og:title') || meta.get('twitter:title') ||
      /<title\b[^>]*>([^<]{0,512})<\/title\s*>/i.exec(head)?.[1] || '',160),
    image:unescapePreview(meta.get('og:image:secure_url') || meta.get('og:image') || meta.get('twitter:image') || ''),
  };
}
// Best-effort bounded cold-fetch quotas per isolate supplement the existing
// public IP limiter. Never write the thumbnail to Supabase/R2.
let previewMinute = -1, previewMisses = 0;
const previewHostMisses = new Map();
function previewColdAllowed(host) {
  const minute = Math.floor(Date.now()/60000);
  if (minute !== previewMinute) { previewMinute = minute; previewMisses = 0; previewHostMisses.clear(); }
  const count = previewHostMisses.get(host) || 0;
  if (previewMisses >= 30 || count >= 4) return false;
  previewMisses++;
  previewHostMisses.set(host,count+1);
  return true;
}
async function externalPreview(url) {
  const cache = globalThis.caches?.default;
  const hash = await crypto.subtle.digest('SHA-256',new TextEncoder().encode(url.href));
  const key = new Request(appSite + '/.internal/link-preview-v1/' +
    Array.from(new Uint8Array(hash), x => x.toString(16).padStart(2,'0')).join(''));
  try {
    const hit = await cache?.match(key);
    if (hit) return await hit.json();
  } catch { /* Cache unavailability must not break the clickable link. */ }
  if (!previewColdAllowed(url.hostname)) return null;
  let card = null;
  try {
    const signal = AbortSignal.timeout(4500);
    const page = await previewFetch(url,signal);
    if (page && /^(?:text\/html|application\/xhtml\+xml)(?:;|$)/i.test(page.response.headers.get('content-type') || '')) {
      const bytes = await previewRead(page.response,previewHtmlLimit,true);
      const metadata = metaForPreview(new TextDecoder().decode(bytes));
      if (metadata.title) {
        card = {url:url.href,host:url.hostname,title:metadata.title};
        const image = previewUrl(metadata.image,page.target);
        if (metadata.image && image) {
          try {
            const photo = await previewFetch(image,signal,true);
            const mime = photo?.response.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
            if (photo && safeTypes.has(mime)) {
              const bytes = await previewRead(photo.response,previewImageLimit);
              if (bytes && validPhoto(bytes,mime)) {
                let binary = '';
                for (let offset=0; offset<bytes.length; offset+=16384) {
                  binary += String.fromCharCode(...bytes.subarray(offset,offset+16384));
                }
                card.image = btoa(binary);
              }
            } else await photo?.response.body?.cancel().catch(()=>{});
          } catch { /* Keep title-only card. */ }
        }
      }
    } else if (page) await page.response.body?.cancel().catch(()=>{});
  } catch { /* A failed site never breaks the feed. */ }
  try { await cache?.put(key,Response.json(card,{headers:{'Cache-Control':'public,max-age='+(card?.image?previewCacheSeconds:600)}})); }
  catch { /* Cache is best effort. */ }
  return card;
}
async function serveLinkPreview(request,env,id) {
  const headers = {'Access-Control-Allow-Origin':appSite};
  if (request.method !== 'GET' || env.FAM_PUBLIC_SHARING !== 'true' ||
      mediaQuotaMode(env) !== 'normal') return reply(request,404,null,'text/plain',privateRobots,headers);
  try {
    // Force fresh public visibility check on every request, even a cache hit.
    const rows = await rpc(env,'fam_public_post',{post_id:id},AbortSignal.timeout(2500));
    const post = Array.isArray(rows) ? rows[0] : null;
    if (!post || post.id !== id || typeof post.body !== 'string' || post.photo_attached || youtubeVideo(post.body))
      return reply(request,404,null,'text/plain',privateRobots,headers);
    const target = publicLinkInBody(post.body);
    if (!target) return reply(request,404,null,'text/plain',privateRobots,headers);
    const card = await externalPreview(target);
    return card ? reply(request,200,JSON.stringify(card),'application/json; charset=utf-8',privateRobots,headers)
      : reply(request,404,null,'text/plain',privateRobots,headers);
  } catch { return reply(request,503,null,'text/plain',privateRobots,headers); }
}

function publicActions(post, canonical) {
  const labels = [['likes','Suka'], ['replies','Balasan'], ['reposts','Repost/kutipan'], ['views','Tayangan']];
  const counts = labels.map(([key, label]) => {
    const value = post[key];
    if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) return '';
    return `<span>${escape(new Intl.NumberFormat('id-ID').format(value))} ${label}</span>`;
  }).join('');
  const wa = 'https://wa.me/?text=' + encodeURIComponent(canonical);
  const telegram = 'https://t.me/share/url?url=' + encodeURIComponent(canonical);
  return `<div class="metrics" aria-label="Jumlah interaksi">${counts}</div>
<label for="share-url">Bagikan postingan</label>
<input class="share-url" id="share-url" type="url" readonly value="${escape(canonical)}">
<div class="links"><a href="${escape(wa)}" rel="noreferrer noopener">WhatsApp</a>
<a href="${escape(telegram)}" rel="noreferrer noopener">Telegram</a></div>`;
}

async function publicPage(request, id, post) {
  const body = post.body.trim();
  const video = youtubeVideo(body);
  const caption = video ? body.replace(/https:\/\/[^\s<>"']+/gi, token => {
    const match = youtubeVideo(token);
    return match ? token.slice(match.raw.length) : token;
  }).replace(/[ \t]+/g, ' ').replace(/ *\n */g, '\n').trim() : body;
  const [first, ...rest] = caption.split('\n');
  const original = video ? await videoTitle(video.key) : '';
  const title = original || short(first.trim() || (video ? 'Video YouTube' : 'Postingan alumni'), 85);
  const compact = first.trim() === title;
  const heading = original || (compact || !caption ? title : 'Postingan alumni');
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
    'og:image:type': 'image/jpeg', ...(image === logo ? logoDimensions : {}),
    'og:image:alt': image === logo ? logoAlt : title,
  };
  const twitter = {
    'twitter:card': 'summary_large_image', 'twitter:title': title,
    'twitter:description': description, 'twitter:image': image, 'twitter:image:alt': image === logo ? logoAlt : title,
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
${video ? `<iframe src="https://www.youtube-nocookie.com/embed/${video.key}" title="Video YouTube" loading="lazy" referrerpolicy="strict-origin-when-cross-origin" allow="encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>
<a href="https://www.youtube.com/watch?v=${video.key}" rel="noreferrer noopener">Tonton di YouTube</a>` : ''}
${publicActions(post, canonical)}
<p><a href="${aboutPage}">Tentang FAMEDIA</a></p>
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
  return reply(request, 200, photo.body, contentType, 'index', { 'Content-Length': String(photo.size) });
}

export async function handlePublicSharing(request, env) {
  const url = new URL(request.url);
  if (url.origin !== site && url.origin !== appSite) return null;
  // Browser-only fallback for Android devices that intercepted a public App Link.
  const reader = url.origin === site && url.pathname === '/baca';
  const readerStatus = reader && /^[1-9][0-9]{0,18}$/.test(url.searchParams.get('status') || '')
    ? url.searchParams.get('status') : null;
  const readerId = reader && new RegExp('^' + uuid + '$', 'i').test(url.searchParams.get('post') || '')
    ? url.searchParams.get('post').toLowerCase() : null;
  const publicRoute = reader || statusPath.test(url.pathname) || postPath.test(url.pathname) ||
    imagePath.test(url.pathname) || thumbPath.test(url.pathname) || linkPreviewPath.test(url.pathname) ||
    /^\/(?:foto\/[1-9][0-9]{0,18}\/?|youtube-title\/[a-zA-Z0-9_-]{11}|sitemap\.xml)$/.test(url.pathname) ||
    (url.pathname === '/' && url.searchParams.has('status') &&
      /WhatsApp|facebookexternalhit|Facebot|meta-externalagent|TelegramBot|Twitterbot/i.test(request.headers.get('user-agent') || ''));
  if (publicRoute) {
    try {
      if (!await publicRateAllowed(request, env)) {
        return reply(request, 429, null, 'text/plain; charset=utf-8', privateRobots, {'Retry-After':'60'});
      }
    } catch {
      return reply(request, 503, null, 'text/plain; charset=utf-8');
    }
  }
  const linkPreview = linkPreviewPath.exec(url.pathname);
  if (url.origin === site && linkPreview) return serveLinkPreview(request,env,linkPreview[1]);
  const titleRequest = /^\/youtube-title\/([a-zA-Z0-9_-]{11})$/.exec(url.pathname);
  if (url.origin === appSite && titleRequest) {
    if (request.method !== 'GET' || env.FAM_PUBLIC_SHARING !== 'true' || mediaQuotaMode(env) === 'maintenance')
      return reply(request,404,null,'text/plain');
    const title = await videoTitle(titleRequest[1]);
    return reply(request,200,JSON.stringify({title}), 'application/json; charset=utf-8', 'noindex',
      { 'Cache-Control': 'private, max-age=' + (title ? 86400 : 300) });
  }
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
      return reply(request,200,bytes,'image/jpeg','noindex',{'Content-Length':String(bytes.length)});
    } catch { return reply(request,503,null,'text/plain'); }
  }
  const card = /^\/foto\/([1-9][0-9]{0,18})\/?$/.exec(url.pathname);
  const legacy = url.pathname === '/' && /WhatsApp|facebookexternalhit|Facebot|meta-externalagent|TelegramBot|Twitterbot/i.test(request.headers.get('user-agent') || '')
    ? /^([1-9][0-9]{0,18})\/?$/.exec(url.searchParams.get('status') || '') : null;
  const preview = (card || legacy)?.[1];
  if (url.origin === appSite && preview && ['GET', 'HEAD'].includes(request.method)) {
    const canonical = appSite + '/foto/' + preview + '?v=2';
    const login = appUrl(null, false, preview);
    let image = logo;
    if (env.FAM_PUBLIC_SHARING === 'true') {
      try {
        const id = await rpc(env, 'fam_photo_preview_id', { requested_status: preview }, AbortSignal.timeout(5000));
        if (typeof id === 'string' && new RegExp('^' + uuid + '$', 'i').test(id)) {
          image = thumbnail(id) + '?v=2';
        }
      } catch { /* Never substitute the original post. */ }
    }
    if (legacy && image === logo) return null;
    const title = 'Postingan khusus anggota FAM';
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
<meta property="og:image:secure_url" content="${image}">
<meta property="og:image:type" content="image/jpeg">
${image === logo ? Object.entries({...logoDimensions, 'og:image:alt': logoAlt}).map(([name, value]) => `<meta property="${name}" content="${value}">`).join('\n') : ''}
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:image" content="${image}">
${image === logo ? `<meta name="twitter:image:alt" content="${logoAlt}">` : ''}`;
    return reply(request, 200, shell(title, head,
      `<article><h1>${title}</h1><p>Masuk untuk membaca postingan dan komentar.</p><a href="${login}">Masuk ke FAMEDIA</a></article>`),
      'text/html; charset=utf-8', robots);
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
  const postId = reader ? readerId : postPath.exec(url.pathname)?.[1]?.toLowerCase();
  const statusMatch = statusPath.exec(url.pathname);
  const requestedStatus = reader ? readerStatus : statusMatch?.[2];
  const imageId = imagePath.exec(url.pathname)?.[1]?.toLowerCase();
  const sitemap = url.pathname === '/sitemap.xml';
  if (!postId && !requestedStatus && !imageId && !sitemap) {
    if (reader || url.pathname.startsWith('/post/')) return unavailable(request);
    if (url.pathname.startsWith('/share-media/')) return reply(request, 404, null, 'text/plain; charset=utf-8');
    return null;
  }
  if (!['GET', 'HEAD'].includes(request.method)) {
    return reply(request, 405, null, 'text/plain; charset=utf-8', privateRobots, { Allow: 'GET, HEAD' });
  }
  if (env.FAM_PUBLIC_SHARING !== 'true') {
    return (postId || requestedStatus) ? unavailable(request, postId, 503) : reply(request, 503, null, 'text/plain; charset=utf-8');
  }
  const signal = AbortSignal.timeout(5000);
  try {
    if (imageId) return await serveImage(request, env, imageId, signal);
    if (sitemap) {
      const rows = await rpc(env, 'fam_public_status_sitemap', {}, signal);
      return await sitemapResponse(request, rows);
    }
    const rows = await rpc(env, 'fam_public_story',
      {post_id: postId ?? null, requested_status: requestedStatus ?? null}, signal);
    const post = rows[0];
    if (!post && statusMatch && url.origin === appSite) {
      const cardUrl = appSite + '/foto/' + statusMatch[2];
      const previewId = await rpc(env, 'fam_photo_preview_id', { requested_status: statusMatch[2] }, signal);
      if (previewId) return reply(request,302,null,'text/plain',privateRobots,{Location:cardUrl});
    }
    if (!post || typeof post.id !== 'string' || !postPath.test('/post/' + post.id) ||
        typeof post.body !== 'string' || (postId && post.id !== postId) ||
        (requestedStatus && post.status_id !== requestedStatus)) return unavailable(request, postId);
    if (statusMatch && canonicalPost(post, post.id) !== appSite + '/' + statusMatch[1] + '/status/' + statusMatch[2]) {
      const canonical = canonicalPost(post, post.id);
      if (!canonical.startsWith(appSite + '/')) return unavailable(request, postId);
      return reply(request, 302, null, 'text/plain; charset=utf-8', 'noindex', { Location: canonical });
    }
    return await publicPage(request, post.id, post);
  } catch {
    return (postId || requestedStatus) ? unavailable(request, postId, 503) : reply(request, 503, null, 'text/plain; charset=utf-8');
  }
}


