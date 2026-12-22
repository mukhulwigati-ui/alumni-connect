// Independent, narrowly scoped Cloudflare quota telemetry. No public HTTP handler
// accepts requests, and this Worker has no R2 binding or deployment credential.
const QUERY = `query FAMQuota($account: string!, $day: Time!, $month: Time!, $recent: Time!, $now: Time!) {
  viewer { accounts(filter: {accountTag: $account}) {
    workersInvocationsAdaptive(limit: 1, filter: {datetime_geq: $day, datetime_leq: $now}) { sum { requests } }
    r2OperationsAdaptiveGroups(limit: 500, filter: {datetime_geq: $month, datetime_leq: $now}) {
      sum { requests } dimensions { actionType }
    }
    r2StorageAdaptiveGroups(limit: 1000, orderBy: [datetime_DESC],
      filter: {datetime_geq: $recent, datetime_leq: $now}) {
      max { payloadSize metadataSize } dimensions { bucketName datetime }
    }
  } }
}`;
const A = new Set('listbuckets putbucket listobjects listobjectsv2 putobject copyobject completemultipartupload createmultipartupload lifecyclestoragetiertransition listmultipartuploads uploadpart uploadpartcopy listparts putbucketencryption putbucketcors putbucketlifecycleconfiguration'.split(' '));
const B = new Set('headbucket headobject getobject usagesummary getbucketencryption getbucketlocation getbucketcors getbucketlifecycleconfiguration'.split(' '));
const FREE = new Set('deleteobject deleteobjects deletebucket abortmultipartupload'.split(' '));
const enc = new TextEncoder();
const count = n => { if (!Number.isSafeInteger(n) || n < 0) throw new Error('invalid count'); return n; };
const stamp = ms => new Date(ms).toISOString().replace(/\.\d{3}Z$/, 'Z');
const utcDay = ms => { const d = new Date(ms); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); };
const utcMonth = ms => { const d = new Date(ms); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1); };
const followingMonth = ms => { const d = new Date(ms); return Date.UTC(d.getUTCFullYear(), d.getUTCMonth()+1, 1); };
export function classify(records) {
  if (!Array.isArray(records) || records.length >= 500) throw new Error('incomplete operation data');
  let a=0,b=0;
  for (const rec of records) {
    const action=rec.dimensions.actionType.toLowerCase().replace(/[^a-z]/g,'');
    const amount=count(rec.sum.requests);
    if (FREE.has(action)) continue;
    if (!B.has(action)) a=count(a+amount);
    if (!A.has(action)) b=count(b+amount);
  }
  return [a,b];
}
export function storage(records, now) {
  if (!Array.isArray(records) || !records.length || records.length >= 1000) throw new Error('incomplete storage data');
  const buckets=new Map();
  for (const rec of records) {
    const observed=Date.parse(rec.dimensions.datetime);
    const name=rec.dimensions.bucketName;
    if (!Number.isFinite(observed) || observed>now || typeof name!=='string' || !name) throw new Error('invalid storage sample');
    const size=count(count(rec.max.payloadSize)+count(rec.max.metadataSize));
    if (!buckets.has(name) || buckets.get(name).observed<observed) buckets.set(name,{observed,size});
  }
  let total=0;
  for (const {observed,size} of buckets.values()) {
    if (now-observed>7200000) throw new Error('stale storage');
    total=count(total+size);
  }
  return total;
}
// Fixed diagnostics contain only stages and HTTP status; never provider
// bodies, raw exceptions, tokens, signatures or request headers.
class MonitorFailure extends Error {}
async function post(url, headers, body, fetcher, stage) {
  let response;
  try {
    // Workers compatibility date 2026-12-01 does not enable redirect:'error'.
    // Manual mode avoids forwarding credentials; the non-2xx guard below
    // rejects every redirect without reading its destination.
    response=await fetcher(url,{method:'POST',headers:{'Content-Type':'application/json',Accept:'application/json',...headers},body:JSON.stringify(body),redirect:'manual',signal:AbortSignal.timeout(20000)});
  } catch (error) {
    // Classify local runtime errors without leaking headers, URLs or provider messages.
    if (error instanceof TypeError && /illegal invocation|incorrect this/i.test(error.message))
      throw new MonitorFailure(stage+' fetch invocation invalid');
    throw new MonitorFailure(stage+' transport unavailable');
  }
  if(!response.ok){
    await response.body?.cancel();
    throw new MonitorFailure(stage+' HTTP '+response.status);
  }
  return response;
}
export async function refresh(env, now=Date.now(), fetcher=(input,init)=>globalThis.fetch(input,init)) {
  const accountId=env.FAM_CF_ACCOUNT, analytics=env.FAM_CF_ANALYTICS_TOKEN, secret=env.FAM_QUOTA_INGEST_SECRET;
  if (!/^[a-f0-9]{32}$/i.test(accountId||'') || !analytics || !secret || secret.length<32 || !env.FAM_QUOTA_PUBLISHABLE_KEY) throw new MonitorFailure('monitor unconfigured');
  const url=new URL(env.FAM_QUOTA_SUPABASE_URL);
  if (url.protocol!=='https:' || url.hostname!=='wkcqdolvkggokbpiyelc.supabase.co' || url.username || url.password || url.port || url.search || url.hash) throw new MonitorFailure('invalid destination');
  const key=await crypto.subtle.importKey('raw',enc.encode(secret),{name:'HMAC',hash:'SHA-256'},false,['sign']);
  const d=utcDay(now), m=utcMonth(now), reset=followingMonth(now);
  const requestAnalytics = () => post('https://api.cloudflare.com/client/v4/graphql',{Authorization:'Bearer '+analytics},
    {query:QUERY,variables:{account:accountId,day:stamp(d),month:stamp(m),recent:stamp(now-7200000),now:stamp(now)}},fetcher,'analytics');
  let response;
  try { response=await requestAnalytics(); }
  catch (error) {
    // Only retry a transient read from the provider; never retry an ingest
    // write or an authorization/rate limit denial.
    if (!(error instanceof MonitorFailure) ||
        !/analytics (transport unavailable|HTTP 50[0234])$/.test(error.message)) throw error;
    response=await requestAnalytics();
  }
  const raw=await response.text();
  if (raw.length>1000000) throw new MonitorFailure('provider response too large');
  const json=JSON.parse(raw);
  const accounts=json.data?.viewer?.accounts;
  if (json.errors?.length || !Array.isArray(accounts) || accounts.length!==1) throw new MonitorFailure('analytics response unavailable');
  const a=accounts[0];
  const failed=[];
  async function publish(metric,used,resetAt,source) {
    const payload=JSON.stringify({metric,used,observed_at:stamp(now),reset_at:resetAt===null?null:stamp(resetAt),source});
    const bytes=new Uint8Array(await crypto.subtle.sign('HMAC',key,enc.encode('fam-quota-v1\n'+payload)));
    const signature=Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('');
    const rsp=await post(url.origin+'/rest/v1/rpc/fam_ingest_quota',{apikey:env.FAM_QUOTA_PUBLISHABLE_KEY},{payload,signature},fetcher,'ingest');
    await rsp.body?.cancel();
  }
  // Keep R2 fresh even if daily Workers analytics is temporarily empty.
  // Never turn missing provider readings into a synthetic zero.
  for (const [metric, read, resetAt, source] of [
    ['worker_requests',()=>{if(a.workersInvocationsAdaptive?.length!==1)throw new Error('workers missing');return count(a.workersInvocationsAdaptive[0].sum.requests);},d+86400000,'provider'],
    ['r2_class_a',()=>classify(a.r2OperationsAdaptiveGroups)[0],reset,'estimate'],
    ['r2_class_b',()=>classify(a.r2OperationsAdaptiveGroups)[1],reset,'estimate'],
    ['r2_storage_bytes',()=>storage(a.r2StorageAdaptiveGroups,now),null,'provider'],
  ]) {
    try { await publish(metric, read(), resetAt, source); }
    catch (error) {
      failed.push(metric+(error instanceof MonitorFailure ? ' ('+error.message+')' : ' (invalid or missing measurement)'));
    }
  }
  if(failed.length) throw new MonitorFailure('quota observation incomplete: '+failed.join(','));
}
export default {
  async fetch() { return new Response('Not found',{status:404}); },
  async scheduled(controller,env,ctx) {
    // Preserve safe stage/status diagnostics in Worker Logs. Await completion
    // so the scheduler records the true outcome of each refresh.
    try {
      await refresh(env);
      console.log('Quota observations refreshed');
    } catch (error) {
      throw new Error(error instanceof MonitorFailure ? error.message : 'Scheduled quota observation unexpected failure');
    }
  },
};

