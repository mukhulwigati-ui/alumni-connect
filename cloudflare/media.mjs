const maxBytes = 2 * 1024 * 1024;
const photoPath = /^\/media\/photos\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/;
const commentPhotoPath = /^\/media\/comment-photos\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/;
const bulletinPhotoPath = /^\/media\/bulletin-photos\/(announcement|agenda)\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}))?$/;
const contentTypes = new Set(['image/jpeg', 'image/png', 'image/webp']);

function error(status, code) {
  return Response.json({ error: code }, { status });
}

function validSize(width, height) {
  return width > 0 && height > 0 && width <= 4096 && height <= 4096;
}

function jpegSize(bytes, view) {
  for (let offset = 2; offset + 4 <= bytes.length;) {
    if (bytes[offset++] !== 255) return false;
    while (bytes[offset] === 255) offset++;
    const marker = bytes[offset++];
    if (marker === 218 || marker === 217 || offset + 2 > bytes.length) return false;
    const length = view.getUint16(offset);
    if (length < 2 || offset + length > bytes.length) return false;
    if ([192, 193, 194].includes(marker)) {
      return length >= 8 && validSize(view.getUint16(offset + 5), view.getUint16(offset + 3));
    }
    offset += length;
  }
  return false;
}

export function validPhoto(bytes, type) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const match = (offset, signature) => signature.every((value, index) => bytes[offset + index] === value);
  switch (type) {
    case 'image/jpeg':
      return bytes.length > 4 && match(0, [0xff, 0xd8, 0xff]) &&
        match(bytes.length - 2, [0xff, 0xd9]) && jpegSize(bytes, view);
    case 'image/png':
      return bytes.length >= 45 && match(0, [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82])
        && match(bytes.length - 12, [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        && validSize(view.getUint32(16), view.getUint32(20));
    case 'image/webp': {
      if (bytes.length < 30 || !match(0, [82, 73, 70, 70]) || !match(8, [87, 69, 66, 80]) ||
          view.getUint32(4, true) !== bytes.length - 8) return false;
      if (match(12, [86, 80, 56, 32]) && match(23, [157, 1, 42])) {
        return validSize(view.getUint16(26, true) & 16383, view.getUint16(28, true) & 16383);
      }
      if (match(12, [86, 80, 56, 76]) && bytes[20] === 47) {
        const dimensions = view.getUint32(21, true);
        return validSize(1 + (dimensions & 16383), 1 + ((dimensions >>> 14) & 16383));
      }
      if (match(12, [86, 80, 56, 88]) && (bytes[20] & 2) === 0) {
        const dimension = offset => 1 + bytes[offset] + bytes[offset + 1] * 256 + bytes[offset + 2] * 65536;
        return validSize(dimension(24), dimension(27));
      }
      return false;
    }
    default:
      return false;
  }
}

async function readPhoto(request) {
  const reader = request.body?.getReader();
  if (!reader) return new Uint8Array();
  const chunks = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxBytes) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return bytes;
}

function settings(env) {
  if (!env.MEDIA_BUCKET || !env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY) return null;
  let url;
  try { url = new URL(env.SUPABASE_URL); } catch { return null; }
  if (url.protocol !== 'https:' && !['localhost', '127.0.0.1'].includes(url.hostname)) return null;
  return url;
}

export function mediaQuotaMode(env) {
  const value = env.MEDIA_QUOTA_MODE ?? 'normal';
  return ['normal', 'limited', 'maintenance'].includes(value) ? value : 'maintenance';
}

export function uploadEnabled(env) {
  return mediaQuotaMode(env) === 'normal' && env.MEDIA_UPLOADS === 'true' &&
    quotaConfigured(env) && settings(env) !== null;
}

function quotaConfigured(env) {
  return typeof env.MEDIA_QUOTA_SECRET === 'string' && env.MEDIA_QUOTA_SECRET.length >= 32;
}

async function reservePhotoQuota(env, db, headers, userId, bytes) {
  const sentAt = Math.floor(Date.now() / 1000);
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw', encoder.encode(env.MEDIA_QUOTA_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const proof = await crypto.subtle.sign('HMAC', key,
    encoder.encode(`fam-r2-quota-v1\n${userId}\n${bytes}\n${sentAt}`));
  const signature = Array.from(new Uint8Array(proof), byte => byte.toString(16).padStart(2, '0')).join('');
  const response = await fetch(new URL('/rest/v1/rpc/fam_reserve_r2', db), {
    method: 'POST',
    headers: { ...headers, 'Content-Type': 'application/json' },
    body: JSON.stringify({ bytes, sent_at: sentAt, signature }),
  });
  return response.ok && await response.json() === true;
}

async function servePhoto(request, env, db, postId, comment = false) {
  const upload = request.method === 'PUT';
  const authorization = request.headers.get('Authorization');
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) return error(401, 'sign_in_required');
  const quotaMode = mediaQuotaMode(env);
  if (quotaMode === 'maintenance' || (upload && quotaMode === 'limited')) return error(503, 'media_quota_limited');
  if (upload && env.MEDIA_UPLOADS !== 'true') return error(503, 'uploads_disabled');
  if (!quotaConfigured(env)) return error(503, 'media_quota_unavailable');

  const headers = { apikey: env.SUPABASE_PUBLISHABLE_KEY, authorization };
  const userResponse = await fetch(new URL('/auth/v1/user', db), { headers });
  if (userResponse.status === 401 || userResponse.status === 403) return error(401, 'sign_in_required');
  if (!userResponse.ok) return error(503, 'auth_unavailable');
  const user = await userResponse.json();

  // Use the caller's JWT and the public client key so PostgREST enforces posts RLS.
  const table = comment ? 'post_comments' : 'posts';
  const lookup = new URL('/rest/v1/' + table, db);
  lookup.search = new URLSearchParams({
    select: comment ? 'id,author_id,photo_attached,photo_key,body' : 'id,author_id,is_repost,photo_attached', id: `eq.${postId}`, limit: '1',
  });
  const postResponse = await fetch(lookup, { headers });
  if (!postResponse.ok) return error(503, 'post_lookup_unavailable');
  const [post] = await postResponse.json();
  if (!post || (comment && (post.body === '[Komentar dihapus oleh pengelola]' || !cleanupId.test(post.photo_key)))) return error(404, 'photo_unavailable');
  const key = comment ? `comment-photos/${post.photo_key}/photo` : `posts/${post.id}/photo`;

  if (!upload) {
    if (!post.photo_attached) return error(404, 'photo_unavailable');
    if (!await reservePhotoQuota(env, db, headers, user.id, 0)) return error(503, 'media_quota_limited');
    const photo = await env.MEDIA_BUCKET.get(key);
    if (!photo || !contentTypes.has(photo.httpMetadata?.contentType)) return error(404, 'photo_unavailable');
    return new Response(photo.body, {
      headers: {
        'Content-Type': photo.httpMetadata.contentType,
        'Content-Length': String(photo.size),
        'Cache-Control': 'private, no-store',
        'X-Content-Type-Options': 'nosniff',
      },
    });
  }

  if (post.author_id !== user.id || post.is_repost) return error(403, 'not_post_author');
  const type = request.headers.get('Content-Type')?.toLowerCase();
  if (!contentTypes.has(type)) return error(415, 'unsupported_photo_type');
  if (Number(request.headers.get('Content-Length')) > maxBytes) return error(413, 'photo_too_large');
  const bytes = await readPhoto(request);
  if (bytes === null) return error(413, 'photo_too_large');
  if (!validPhoto(bytes, type)) return error(415, 'invalid_photo');

  if (!await reservePhotoQuota(env, db, headers, user.id, bytes.byteLength)) return error(503, 'media_quota_limited');

  const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)),
    value => value.toString(16).padStart(2, '0')).join('');
  const stored = await env.MEDIA_BUCKET.put(key, bytes, {
    onlyIf: { etagDoesNotMatch: '*' },
    httpMetadata: { contentType: type },
    customMetadata: { sha256: hash },
  });
  if (!stored) {
    const existing = await env.MEDIA_BUCKET.head(key);
    if (!existing || existing.customMetadata?.sha256 !== hash) {
      return error(409, 'different_photo_exists');
    }
  }
  // Attach the existing object after retrying a request whose response or DB update was interrupted.
  const update = new URL('/rest/v1/' + table, db);
  update.search = new URLSearchParams({ id: `eq.${post.id}`, select: 'id', ...(comment && { photo_key: `eq.${post.photo_key}` }) });
  const response = await fetch(update, {
    method: 'PATCH',
    headers: { ...headers, 'Content-Type': 'application/json', Prefer: 'return=representation' },
    body: JSON.stringify({ photo_attached: true }),
  });
  if (!response.ok || (await response.json()).length !== 1) return error(503, 'photo_attachment_pending');
  return Response.json({ attached: true, created: stored !== null }, { status: stored ? 201 : 200 });
}


async function serveBulletinPhoto(request, env, db, kind, id, version) {
  const upload = request.method === 'PUT';
  if (upload ? version !== undefined : !version) return error(404, 'photo_unavailable');
  const authorization = request.headers.get('Authorization');
  if (!authorization || !/^Bearer \S+$/i.test(authorization)) return error(401, 'sign_in_required');
  const quotaMode = mediaQuotaMode(env);
  if (quotaMode === 'maintenance' || (upload && quotaMode === 'limited')) return error(503, 'media_quota_limited');
  if (upload && env.MEDIA_UPLOADS !== 'true') return error(503, 'uploads_disabled');
  if (!quotaConfigured(env)) return error(503, 'media_quota_unavailable');
  const headers = { apikey: env.SUPABASE_PUBLISHABLE_KEY, authorization };
  const userResponse = await fetch(new URL('/auth/v1/user', db), { headers });
  if (userResponse.status === 401 || userResponse.status === 403) return error(401, 'sign_in_required');
  if (!userResponse.ok) return error(503, 'auth_unavailable');
  const user = await userResponse.json();
  const table = kind === 'announcement' ? 'fam_announcements' : 'alumni_events';
  const lookup = new URL('/rest/v1/' + table, db);
  lookup.search = new URLSearchParams({ select: 'id,school_id,photo_key', id: `eq.${id}`, limit: '1' });
  // Caller JWT: existing school-membership RLS still controls every read.
  const response = await fetch(lookup, { headers });
  if (!response.ok) return error(503, 'bulletin_lookup_unavailable');
  const [entry] = await response.json();
  if (!entry) return error(404, 'photo_unavailable');
  if (!upload) {
    if (entry.photo_key !== version) return error(404, 'photo_unavailable');
    if (!await reservePhotoQuota(env, db, headers, user.id, 0)) return error(503, 'media_quota_limited');
    const photo = await env.MEDIA_BUCKET.get(`bulletin-photos/${version}/photo`);
    if (!photo || !contentTypes.has(photo.httpMetadata?.contentType)) return error(404, 'photo_unavailable');
    return new Response(photo.body, { headers: {
      'Content-Type': photo.httpMetadata.contentType, 'Content-Length': String(photo.size),
      'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff',
    } });
  }
  const rpc = async (name, body) => fetch(new URL('/rest/v1/rpc/' + name, db), {
    method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const admin = await rpc('fam_is_admin', { sid: entry.school_id });
  if (!admin.ok) return error(503, 'admin_lookup_unavailable');
  if (await admin.json() !== true) return error(403, 'not_bulletin_admin');
  const previous = new URL(request.url).searchParams.get('previous');
  if (previous === null || (previous !== '' && !cleanupId.test(previous))) return error(400, 'invalid_previous_photo');
  const previousKey = previous || null;
  if (entry.photo_key !== previousKey) return error(409, 'photo_changed');
  const type = request.headers.get('Content-Type')?.toLowerCase();
  if (!contentTypes.has(type)) return error(415, 'unsupported_photo_type');
  if (Number(request.headers.get('Content-Length')) > maxBytes) return error(413, 'photo_too_large');
  const bytes = await readPhoto(request);
  if (bytes === null) return error(413, 'photo_too_large');
  if (!validPhoto(bytes, type)) return error(415, 'invalid_photo');
  if (!await reservePhotoQuota(env, db, headers, user.id, bytes.byteLength)) return error(503, 'media_quota_limited');
  const reserved = await rpc('fam_reserve_bulletin_photo', { kind, target_id: id, previous_key: previousKey });
  if (!reserved.ok) return error(503, 'photo_reservation_unavailable');
  const key = await reserved.json();
  if (typeof key !== 'string' || !cleanupId.test(key)) return error(409, 'photo_reservation_denied');
  // The reserved unique key is tracked even if a PUT or attach is interrupted.
  // No overwrite of an older visible photo and no public R2 route.
  const stored = await env.MEDIA_BUCKET.put(`bulletin-photos/${key}/photo`, bytes, {
    onlyIf: { etagDoesNotMatch: '*' }, httpMetadata: { contentType: type },
  });
  if (!stored) return error(409, 'photo_key_exists');
  const encoder = new TextEncoder();
  const signingKey = await crypto.subtle.importKey('raw', encoder.encode(env.MEDIA_QUOTA_SECRET),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const proof = await crypto.subtle.sign('HMAC', signingKey,
    encoder.encode(['fam-r2-bulletin-attach-v1', user.id, kind, id, key, previousKey ?? ''].join('\n')));
  const signature = Array.from(new Uint8Array(proof), b => b.toString(16).padStart(2, '0')).join('');
  const attached = await rpc('fam_set_bulletin_photo', {
    kind, target_id: id, new_key: key, previous_key: previousKey, proof: signature,
  });
  if (!attached.ok) return error(503, 'photo_attachment_pending');
  if (await attached.json() !== true) return error(409, 'photo_changed');
  return Response.json({ attached: true, photo_key: key }, { status: 201 });
}


const cleanupPath = '/media/internal/cleanup';
const cleanupId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// The dispatcher signs the exact inner JSON string. The DB also issues a one-use claim.
async function cleanupPhotos(request, env) {
  if (request.method !== 'POST') return error(405, 'method_not_allowed');
  const db = settings(env);
  const secret = env.MEDIA_CLEANUP_SECRET;
  if (!db || !secret || secret.length < 32) return error(503, 'cleanup_disabled');

  const timestamp = request.headers.get('X-FAM-Timestamp') ?? '';
  const signature = request.headers.get('X-FAM-Signature') ?? '';
  if (!/^\d{10}$/.test(timestamp) || Math.abs(Date.now() / 1000 - Number(timestamp)) > 300 ||
      !/^[0-9a-f]{64}$/.test(signature)) return error(401, 'cleanup_unauthorized');

  const reader = request.body?.getReader();
  if (!reader) return error(400, 'invalid_cleanup');
  let raw = '';
  let size = 0;
  const decoder = new TextDecoder('utf-8', { fatal: true });
  let payload;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 8192) {
        await reader.cancel();
        return error(413, 'cleanup_too_large');
      }
      raw += decoder.decode(value, { stream: true });
    }
    raw += decoder.decode();
    payload = JSON.parse(raw).payload;
    if (typeof payload !== 'string') return error(400, 'invalid_cleanup');
  } catch {
    return error(400, 'invalid_cleanup');
  } finally {
    reader.releaseLock();
  }

  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['verify', 'sign']);
  const signatureBytes = Uint8Array.from(signature.match(/../g), value => Number.parseInt(value, 16));
  const valid = await crypto.subtle.verify('HMAC', key, signatureBytes,
    encoder.encode(`fam-r2-cleanup-v2\n${timestamp}\n${payload}`));
  if (!valid) return error(401, 'cleanup_unauthorized');

  let batch, action, ids, kind;
  try { ({ batch, action, ids, kind = 'post' } = JSON.parse(payload)); } catch { return error(400, 'invalid_cleanup'); }
  if (typeof batch !== 'string' || !cleanupId.test(batch) || !['preview', 'delete'].includes(action) ||
      !['post','comment','bulletin'].includes(kind) || (kind !== 'post' && action !== 'delete') ||
      !Array.isArray(ids) || ids.length < 1 || ids.length > 100 || new Set(ids).size !== ids.length ||
      ids.some(id => typeof id !== 'string' || !cleanupId.test(id))) return error(400, 'invalid_cleanup');
  if (action === 'delete' && env.MEDIA_CLEANUP_DELETE !== 'true') return error(503, 'cleanup_dry_run');

  const signedClaim = await crypto.subtle.sign('HMAC', key, encoder.encode(kind === 'bulletin' ? `fam-r2-bulletin-claim-v1\n${batch}` : kind === 'comment' ? `fam-r2-comment-claim-v1\n${batch}` : `fam-r2-claim-v2\n${batch}`));
  const proof = Array.from(new Uint8Array(signedClaim), byte => byte.toString(16).padStart(2, '0')).join('');
  const claim = await fetch(new URL(kind === 'bulletin' ? '/rest/v1/rpc/fam_claim_bulletin_photo_cleanup' : kind === 'comment' ? '/rest/v1/rpc/fam_claim_comment_photo_cleanup' : '/rest/v1/rpc/fam_claim_r2_cleanup', db), {
    method: 'POST',
    headers: { apikey: env.SUPABASE_PUBLISHABLE_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ batch_id: batch, proof }),
  });
  if (!claim.ok) return error(503, 'cleanup_claim_unavailable');
  if (await claim.json() !== true) return error(409, 'cleanup_claim_denied');
  if (action === 'delete') await env.MEDIA_BUCKET.delete(ids.map(id => kind === 'bulletin' ? `bulletin-photos/${id}/photo` : kind === 'comment' ? `comment-photos/${id}/photo` : `posts/${id}/photo`));
  return Response.json({ batch, action, count: ids.length, ...(kind !== 'post' && { kind }) });
}

export async function handleMedia(request, env) {
  const path = new URL(request.url).pathname;
  if (path === cleanupPath) {
    try { const response = await cleanupPhotos(request, env); response.headers.set('Cache-Control','no-store'); return response; }
    catch { return error(503,'cleanup_failed'); }
  }
  if (path !== '/media/health' && !path.startsWith('/media/photos/') && !path.startsWith('/media/comment-photos/') && !path.startsWith('/media/bulletin-photos/')) return null;
  const origin = request.headers.get('Origin');
  const origins = new Set(['https://famedia.web.id', ...(env.MEDIA_ALLOWED_ORIGINS ?? '').split(',').map(value => value.trim()).filter(Boolean)]);
  if (origin && !origins.has(origin)) return error(403, 'origin_denied');
  const headers = { 'Cache-Control': 'no-store', Vary: 'Origin' };
  if (origin) headers['Access-Control-Allow-Origin'] = origin;
  let response;
  try {
    const db = settings(env);
    if (path === '/media/health' && request.method === 'GET') {
      response = Response.json({ upload_enabled: uploadEnabled(env), quota_guard: 2 });
    } else if (request.method === 'OPTIONS') {
      headers['Access-Control-Allow-Methods'] = 'GET, PUT, OPTIONS';
      headers['Access-Control-Allow-Headers'] = 'Authorization, Content-Type';
      response = new Response(null, { status: 204 });
    } else {
      const bulletinMatch = bulletinPhotoPath.exec(path);
      const commentMatch = commentPhotoPath.exec(path);
      const match = commentMatch ?? photoPath.exec(path);
      if (!match && !bulletinMatch) response = error(404, 'photo_unavailable');
      else if (!['GET', 'PUT'].includes(request.method)) response = error(405, 'method_not_allowed');
      else if (!db) response = error(503, 'media_unavailable');
      else if (bulletinMatch) response = await serveBulletinPhoto(request, env, db, ...bulletinMatch.slice(1));
      else response = await servePhoto(request, env, db, match[1], commentMatch !== null);
    }
  } catch {
    response = error(503, 'media_unavailable');
  }
  for (const [name, value] of Object.entries(headers)) {
    if (!response.headers.has(name)) response.headers.set(name, value);
  }
  return response;
}
