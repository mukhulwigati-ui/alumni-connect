import test,{before,after} from 'node:test';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {startFixture} from './fixture.mjs';
import {createServer} from 'node:net';
let fixture,server,origin;
let output='';
async function freePort(){const s=createServer();await new Promise(r=>s.listen(0,'127.0.0.1',r));const p=s.address().port;await new Promise(r=>s.close(r));return p;}
before(async()=>{
 fixture=await startFixture();const p=await freePort();origin='http://127.0.0.1:'+p;
 server=spawn(process.execPath,['build/index.js'],{env:{...process.env,HOST:'127.0.0.1',PORT:String(p),ORIGIN:origin,FAM_PREVIEW_SUPABASE_URL:fixture.url,FAM_PREVIEW_SUPABASE_KEY:'sb_publishable_fixture_test'},stdio:['ignore','pipe','pipe']});
 server.stdout.on('data',x=>output+=x);server.stderr.on('data',x=>output+=x);
 for(let i=0;i<100;i++){try{if((await fetch(origin)).ok)return;}catch{} await new Promise(r=>setTimeout(r,100));}
 throw Error('preview failed to start: '+output);
});
after(async()=>{server?.kill();await fixture?.close();});
const client=()=>{const jar=new Map();return async(path,options={})=>{
 const headers=new Headers(options.headers);headers.set('accept','text/html');
 if(jar.size) headers.set('cookie',[...jar].map(([k,v])=>k+'='+v).join('; '));
 const res=await fetch(origin+path,{...options,headers,redirect:'manual'});
 for(const c of res.headers.getSetCookie()){const [nameValue,...attrs]=c.split(';');const i=nameValue.indexOf('=');const name=nameValue.slice(0,i),value=nameValue.slice(i+1);if(!value||attrs.some(x=>x.trim()==='Max-Age=0'))jar.delete(name);else jar.set(name,value);}
 return res;
};};
async function login(c,email,opts={}){return c('/',{method:'POST',headers:{origin,'content-type':'application/x-www-form-urlencoded',...opts.headers},body:new URLSearchParams({email,password:'synthetic-only',...opts.fields})});}
function privateHeaders(res){assert.match(res.headers.get('cache-control'),/private, no-store/);assert.match(res.headers.get('x-robots-tag'),/noindex/);assert.match(res.headers.get('content-security-policy')||'',/default-src 'self'/);}
test('SSR login HTML and no production connection',async()=>{
 const res=await fetch(origin);assert.equal(res.status,200);privateHeaders(res);let html=await res.text();assert.match(html,/Masuk ke FAM FAALUJA/);assert.match(html,/Pratinjau lokal/);assert.doesNotMatch(html,/supabase\.co|sb_publishable_fixture_test|access_token/);
});
test('anonymous visitor denied feed, zero post reads',async()=>{
 const prev=fixture.counts['/rest/v1/posts']||0;const res=await client()('/feed');assert.equal(res.status,303);assert.equal(res.headers.get('location'),'/');assert.equal(fixture.counts['/rest/v1/posts']||0,prev);
});
test('cross-origin form denied',async()=>{
 const c=client();const res=await login(c,'approved@example.invalid',{headers:{origin:'https://bad.example.invalid'}});assert.equal(res.status,403);
});
test('real email rejected before upstream auth',async()=>{
 const before=fixture.counts['/auth/v1/token']||0;const res=await login(client(),'real@domain.invalid');assert.equal(res.status,400);assert.equal(fixture.counts['/auth/v1/token']||0,before);
});
test('approved feed isolated, HTTP-only session cookie, bounded calls',async()=>{
 const c=client();const r=await login(c,'approved@example.invalid');assert.equal(r.status,303);assert.equal(r.headers.get('location'),'/feed');assert.match(r.headers.getSetCookie().join(';'),/HttpOnly/i);assert.match(r.headers.getSetCookie().join(';'),/SameSite=Lax/i);assert.match(r.headers.get('cache-control'),/no-store/);
 const counts={...fixture.counts};const feed=await c('/feed');assert.equal(feed.status,200);privateHeaders(feed);const html=await feed.text();assert.match(html,/Data khusus pengujian Amin/);assert.doesNotMatch(html,/Data khusus pengujian Salim|refresh_token|access_token|sb_publishable_fixture_test/);const delta=Object.entries(fixture.counts).reduce((n,[k,v])=>n+v-(counts[k]||0),0);assert.ok(delta<=6, 'upstream calls: '+delta);
 const second=client();assert.equal((await login(second,'second@example.invalid')).status,303);const html2=await (await second('/feed')).text();assert.match(html2,/Data khusus pengujian Salim/);assert.doesNotMatch(html2,/Data khusus pengujian Amin/);
});
test('pending member cannot fetch timeline',async()=>{
 const c=client();assert.equal((await login(c,'pending@example.invalid')).status,303);const before=fixture.counts['/rest/v1/posts']||0;const html=await (await c('/feed')).text();assert.match(html,/belum terverifikasi/);assert.doesNotMatch(html,/Data khusus pengujian/);assert.equal(fixture.counts['/rest/v1/posts']||0,before);
});
test('fake cookie cannot grant access',async()=>{
 const response=await fetch(origin+'/feed',{redirect:'manual',headers:{cookie:'fam-preview-auth=base64-eyJ1c2VyIjp7ImlkIjoiYWRtaW4ifX0'}});assert.equal(response.status,303);
});
test('logout clears session and restricts feed',async()=>{
 const c=client();await login(c,'approved@example.invalid');const l=await c('/logout',{method:'POST',headers:{origin,'content-type':'application/x-www-form-urlencoded'},body:''});assert.equal(l.status,303);assert.equal((await c('/feed')).status,303);
});

test('migrate real schema, cross-school and escaped content',async()=>{
 assert.ok(fixture.stage.migrationCount>=40);
 const outside=client();await login(outside,'outside@example.invalid');
 const outsidePage=await (await outside('/feed')).text();assert.match(outsidePage,/belum terverifikasi/);assert.doesNotMatch(outsidePage,/Data khusus pengujian/);
 const c=client();await login(c,'approved@example.invalid');const feed=await (await c('/feed')).text();
 assert.match(feed,/Contoh &lt;script>alert\(1\)&lt;\/script> &amp; teks/);
 assert.doesNotMatch(feed,/<script>alert\(1\)<\/script>/);
 assert.equal((feed.match(/class="post"/g)||[]).length,20);
 assert.doesNotMatch(feed,/Data khusus pengujian Fulan/);
});
const path=(id)=>'/media/photo/00000000-0000-4000-8000-'+String(id).padStart(12,'0');
test('private photo: anonymous, pending, cross-school, blocked and unknown denied without R2 access',async()=>{
 const count=fixture.counts['bucket.get']||0;
 assert.equal((await client()(path(100))).status,401);
 for(const email of ['pending@example.invalid','outside@example.invalid','second@example.invalid']){
  const c=client();await login(c,email);assert.equal((await c(path(100))).status,404);
 }
 const c=client();await login(c,'approved@example.invalid');
 assert.equal((await c(path(999))).status,404);
 assert.equal((await c(path(100),{method:'HEAD'})).status,405);
 assert.equal((await c('/media/photo/not-a-uuid')).status,404);
 assert.equal(fixture.counts['bucket.get']||0,count);
});
test('approved photo through actual Worker and real quota reservation',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const count=fixture.counts['bucket.get']||0;const reserved=Number(await fixture.stage.reservations()||0);
 const calls={...fixture.counts};
 const r=await c(path(100));assert.equal(r.status,200);assert.equal(r.headers.get('content-type'),'image/webp');assert.match(r.headers.get('cache-control'),/private, no-store/);
 assert.equal(r.headers.get('cross-origin-resource-policy'),'same-origin');
 const bytes=Buffer.from(await r.arrayBuffer());assert.equal(bytes.toString('ascii',0,4),'RIFF');assert.equal(bytes.toString('ascii',8,12),'WEBP');
 assert.equal(fixture.counts['bucket.get'],count+1);
 // One worker auth call, one RLS post query, one real quota RPC, one R2 GET.
 for(const route of ['/auth/v1/user','/rest/v1/posts','/rest/v1/rpc/fam_reserve_r2'])assert.equal(fixture.counts[route]-(calls[route]||0),1,route);
 assert.ok(Number(await fixture.stage.reservations())>reserved);
 const other=client();await login(other,'second@example.invalid');
 assert.equal((await other(path(100))).status,404);
});
test('media quota protection prevents automatic photo requests and denies direct object read',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const count=fixture.counts['bucket.get']||0;
 await fixture.stage.setMediaMode(4);
 try{
  const feed=await (await c('/feed')).text();assert.match(feed,/Muat foto/);assert.doesNotMatch(feed,/src="\/media\/photo\//);
  assert.equal((await c(path(100))).status,503);assert.equal(fixture.counts['bucket.get']||0,count);
 }finally{await fixture.stage.setMediaMode(0);}
 const restored=await (await c('/feed')).text();assert.match(restored,/src="\/media\/photo\//);
});
test('community quota disables feed without extra post query; logout invalidates photo',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 await fixture.stage.setQuotaMode(4);
 try{const before=fixture.counts['/rest/v1/posts']||0;const html=await (await c('/feed')).text();assert.match(html,/sementara dibatasi/);assert.equal(fixture.counts['/rest/v1/posts']||0,before);}
 finally{await fixture.stage.setQuotaMode(0);}
 await c('/logout',{method:'POST',headers:{origin,'content-type':'application/x-www-form-urlencoded'},body:''});
 assert.equal((await c(path(100))).status,401);
});
test('unblocked approved alumni can view another alumni photo; revoked identity cannot',async()=>{
 const c=client();assert.equal((await login(c,'friend@example.invalid')).status,303);
 const photo=await c(path(100));assert.equal(photo.status,200);
 const count=fixture.counts['bucket.get']||0;fixture.revoke('friend@example.invalid');
 assert.equal((await c(path(100))).status,401);
 assert.equal((await c('/feed')).status,303);
 assert.equal(fixture.counts['bucket.get']||0,count);
});
