import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import {refresh,classify,storage} from './quota-monitor.mjs';
const now=Date.parse('2026-12-16T00:05:00Z');
const env={FAM_CF_ACCOUNT:'a'.repeat(32),FAM_CF_ANALYTICS_TOKEN:'read-only-test',FAM_QUOTA_INGEST_SECRET:'s'.repeat(40),FAM_QUOTA_SUPABASE_URL:'https://wkcqdolvkggokbpiyelc.supabase.co',FAM_QUOTA_PUBLISHABLE_KEY:'test'};
const operations=[{dimensions:{actionType:'PutObject'},sum:{requests:3}},{dimensions:{actionType:'GetObject'},sum:{requests:7}},{dimensions:{actionType:'new_unknown'},sum:{requests:2}},{dimensions:{actionType:'DeleteObject'},sum:{requests:100}}];
const records=[{dimensions:{bucketName:'test',datetime:'2026-12-16T00:00:00Z'},max:{payloadSize:1000,metadataSize:50}},{dimensions:{bucketName:'test',datetime:'2026-12-15T23:00:00Z'},max:{payloadSize:2000,metadataSize:50}}];
assert.deepEqual(classify(operations),[5,9]); assert.equal(storage(records,now),1050);
assert.throws(()=>storage(records,now+10000000),/stale/);
let received=[];
const account={workersInvocationsAdaptive:[{sum:{requests:25}}],r2OperationsAdaptiveGroups:operations,r2StorageAdaptiveGroups:records};
const fetcher=async (url,options)=>{
 assert.equal(options.redirect,'manual');
 const body=JSON.parse(options.body);
 if(url.includes('api.cloudflare.com')){
  assert.equal(options.headers.Authorization,'Bearer read-only-test');
  assert.equal(body.variables.day,'2026-12-16T00:00:00Z');
  return Response.json({data:{viewer:{accounts:[account]}}});
 }
 assert.equal(url,'https://wkcqdolvkggokbpiyelc.supabase.co/rest/v1/rpc/fam_ingest_quota');
 assert.equal(options.headers.apikey,'test');
 assert.equal(body.signature,createHmac('sha256',env.FAM_QUOTA_INGEST_SECRET).update('fam-quota-v1\n'+body.payload).digest('hex'));
 received.push(JSON.parse(body.payload));
 return new Response(null,{status:204});
};
await refresh(env,now,fetcher);
assert.equal(received.length,4);
assert.equal(received[0].reset_at,'2026-12-17T00:00:00Z');
assert.equal(received[1].reset_at,'2027-01-01T00:00:00Z');
assert.equal(received[3].reset_at,null);
// Node's fetch permits detached invocation, unlike Workers runtime methods.
// Emulate a strict global receiver and test the default path (not an injected fetcher).
const originalFetch=globalThis.fetch;
try {
 globalThis.fetch=function(url,options){
  assert.equal(this,globalThis);
  return fetcher(url,options);
 };
 received=[];
 await refresh(env,now);
 assert.equal(received.length,4);
} finally { globalThis.fetch=originalFetch; }
let providerCalls=0;
received=[];
await refresh(env,now,async (url,options)=>{
 if(url.includes('api.cloudflare.com') && ++providerCalls===1)return new Response(null,{status:502});
 return fetcher(url,options);
});
assert.equal(providerCalls,2);
assert.equal(received.length,4);
providerCalls=0;
await assert.rejects(refresh(env,now,async ()=>{
 providerCalls++; return new Response('sensitive provider body',{status:403});
}), error=>error.message==='analytics HTTP 403');
assert.equal(providerCalls,1);
// Older Workers dates reject redirect:'error' before making any subrequest.
// Manual mode must reject an actual redirect without sending secrets anywhere else.
let redirectCalls=0;
await assert.rejects(refresh(env,now,async (url,options)=>{
 redirectCalls++;
 assert.equal(url,'https://api.cloudflare.com/client/v4/graphql');
 assert.equal(options.redirect,'manual');
 return new Response(null,{status:302,headers:{Location:'https://example.invalid'}});
}),error=>error.message==='analytics HTTP 302');
assert.equal(redirectCalls,1);
received=[];
await assert.rejects(refresh(env,now,async (url,options)=>{
 if(url.includes('api.cloudflare.com'))return fetcher(url,options);
 return new Response('sensitive ingest body',{status:401});
}), error=>error.message.includes('ingest HTTP 401') && !error.message.includes('sensitive'));
assert.equal(received.length,0);
account.workersInvocationsAdaptive=[];received=[];
await assert.rejects(refresh(env,now,fetcher),/worker_requests/);
assert.equal(received.length,3);
assert.ok(received.every(r=>r.metric!=='worker_requests'));
await assert.rejects(refresh({...env,FAM_QUOTA_SUPABASE_URL:'https://example.invalid'},now,fetcher),/invalid destination/);
console.log('quota monitor tests passed');

