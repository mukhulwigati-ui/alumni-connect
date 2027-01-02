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
