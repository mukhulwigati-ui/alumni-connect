import assert from 'node:assert/strict';
import {createHmac} from 'node:crypto';
import test from 'node:test';
import {handleMedia} from './media.mjs';
const id='30000000-0000-0000-0000-000000000001';
const secret='synthetic-test-secret';
const path='https://example.test/media/internal/cleanup';
const make=(ids, key=secret, offset=0)=>{
  const body=JSON.stringify({ids});
  const timestamp=String(Math.floor(Date.now()/1000)+offset);
  const signature=createHmac('sha256',key).update('fam-r2-cleanup-v1\n'+timestamp+'\n'+body).digest('hex');
  return new Request(path,{method:'POST',body,headers:{'X-FAM-Timestamp':timestamp,'X-FAM-Signature':signature}});
};
test('cleanup is disabled without secret and rejects forged, stale or non-post paths',async()=>{
  const calls=[];
  const env={MEDIA_BUCKET:{delete:async keys=>calls.push(keys)}};
  assert.equal((await handleMedia(make([id]),env)).status,503);
  env.MEDIA_CLEANUP_SECRET=secret;
  assert.equal((await handleMedia(make([id],'wrong'),env)).status,401);
  assert.equal((await handleMedia(make([id],secret,-301),env)).status,401);
  assert.equal((await handleMedia(make(['avatars/user']),env)).status,400);
  assert.equal((await handleMedia(make([id,'../banner']),env)).status,400);
  assert.equal(calls.length,0);
  assert.equal((await handleMedia(make([id,id]),env)).status,200);
  assert.deepEqual(calls,[['posts/'+id+'/photo']]);
});
test('cleanup storage failure is retryable',async()=>{
  const env={MEDIA_CLEANUP_SECRET:secret,MEDIA_BUCKET:{delete:async()=>{throw Error('temporary failure')}}};
  assert.equal((await handleMedia(make([id]),env)).status,503);
});
