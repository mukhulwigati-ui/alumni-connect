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
 const counts={...fixture.counts};const feed=await c('/feed');assert.equal(feed.status,200);privateHeaders(feed);const html=await feed.text();assert.match(html,/Data khusus pengujian Amin/);assert.doesNotMatch(html,/Data khusus pengujian Salim|refresh_token|access_token|sb_publishable_fixture_test/);const delta=Object.entries(fixture.counts).reduce((n,[k,v])=>n+v-(counts[k]||0),0);assert.ok(delta<=8, 'upstream calls: '+delta);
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

const op=()=>crypto.randomUUID();
const postPath=id=>'/app/post/'+id;
const uuidPost=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const submit=(c,path,fields,extra={})=>c(path,{method:'POST',headers:{origin,'content-type':'application/x-www-form-urlencoded',...extra},body:new URLSearchParams(fields)});
const publish=(c,fields,extra={})=>submit(c,'/feed?/publish',{audience:'private',...fields},extra);
const comment=(c,id,fields,extra={})=>submit(c,postPath(id)+'?/comment',{parent:'',...fields},extra);

test('posting requires explicit current terms, private default and duplicate-safe submission',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const body='Pesan pribadi alumni uji 😀',operation=op();
 const before=fixture.counts['/rest/v1/posts']||0;
 const noTerms=await publish(c,{body,operation});assert.equal(noTerms.status,428);assert.match(await noTerms.text(),/Setujui ketentuan layanan/);
 const attempt=await publish(c,{body,operation,terms:'yes'});assert.equal(attempt.status,303);
 const results=await Promise.all([publish(c,{body,operation}),publish(c,{body,operation})]);
 for(const r of results)assert.equal(r.status,303);
 const rows=await fixture.stage.asUser('00000000-0000-4000-8000-000000000011','select id,body,is_public from public.posts where web_submission_id=$1',[operation]);
 assert.equal(rows.length,1);assert.equal(rows[0].body,body);assert.equal(rows[0].is_public,false);
 const changed=await publish(c,{body:'Berubah',operation});assert.equal(changed.status,409);
 const feed=await (await c('/feed')).text();assert.match(feed,/Pesan pribadi alumni uji 😀/);assert.doesNotMatch(feed,new RegExp(operation));
});

test('public audience needs explicit confirmation, and invalid/forged form is rejected or harmless',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const operation=op(),body='Publik sintetis saja';
 assert.equal((await publish(c,{body,operation,audience:'public'})).status,400);
 assert.equal((await publish(c,{body,operation,audience:'public',publicConsent:'yes'})).status,303);
 const rows=await fixture.stage.asUser('00000000-0000-4000-8000-000000000011','select body,is_public,author_id from public.posts where web_submission_id=$1',[operation]);
 assert.equal(rows.length,1);assert.equal(rows[0].is_public,true);
 const spoof=op();assert.equal((await publish(c,{body:'Tidak boleh memalsukan penulis',operation:spoof,author_id:'00000000-0000-4000-8000-000000000012',school_id:'10000000-0000-0000-0000-000000000002'})).status,303);
 const written=await fixture.stage.asUser('00000000-0000-4000-8000-000000000011','select author_id,school_id from public.posts where web_submission_id=$1',[spoof]);
 assert.deepEqual(written,[{author_id:'00000000-0000-4000-8000-000000000011',school_id:'7612b62c-9db4-46a8-8fb2-77be080e25d1'}]);
 assert.equal((await publish(c,{body:'x',operation:op(),audience:'unknown'})).status,400);
 assert.equal((await publish(c,{body:'x'.repeat(2001),operation:op()})).status,400);
});

test('pending, outside, revoked, and cross-origin cannot post; database quota blocks direct writes',async()=>{
 for(const email of ['pending@example.invalid','outside@example.invalid']){
  const c=client();await login(c,email);assert.equal((await publish(c,{body:'Ditolak',operation:op(),terms:'yes'})).status,403);
 }
 const c=client();await login(c,'approved@example.invalid');
 assert.equal((await publish(c,{body:'CSRF',operation:op()},{origin:'https://bad.example.invalid'})).status,403);
 await fixture.stage.setQuotaMode(3);
 try{
  assert.equal((await publish(c,{body:'Kuota penuh',operation:op()})).status,429);
  await assert.rejects(fixture.stage.asUser('00000000-0000-4000-8000-000000000011',"insert into public.posts(school_id,body) values('7612b62c-9db4-46a8-8fb2-77be080e25d1','quota denied')"),/Community quota limited/);
 }finally{await fixture.stage.setQuotaMode(0);}
 fixture.revoke('approved@example.invalid');assert.equal((await publish(c,{body:'Expired',operation:op()})).status,303);
 const own='00000000-0000-4000-8000-000000000011';
 await assert.rejects(fixture.stage.asUser(own,"insert into public.posts(school_id,author_id,body) values('7612b62c-9db4-46a8-8fb2-77be080e25d1','00000000-0000-4000-8000-000000000012','forged')"),/permission denied/i);
});

test('nested comments: actual RLS, parent relationship, idempotent reply and visible hierarchy',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const pid=uuidPost(100),root=op(),reply=op(),child=op();
 const rootResponse=await comment(c,pid,{body:'Komentar utama uji',operation:root});
 assert.equal(rootResponse.status,303);assert.equal(rootResponse.headers.get('location'),postPath(pid)+'#comment-'+root);
 const friend=client();await login(friend,'friend@example.invalid');
 assert.equal((await comment(friend,pid,{body:'Balasan teman uji',operation:reply,parent:root,terms:'yes'})).status,303);
 assert.equal((await comment(friend,pid,{body:'Balasan teman uji',operation:reply,parent:root})).status,303);
 assert.equal((await comment(c,pid,{body:'Balasan tingkat kedua',operation:child,parent:reply})).status,303);
 const html=await(await c(postPath(pid))).text();assert.match(html,/Komentar utama uji/);assert.match(html,/Balasan teman uji/);assert.match(html,/Balasan tingkat kedua/);
 for(const x of [root,reply,child])assert.match(html,new RegExp('id="comment-'+x+'"'));
 const rows=await fixture.stage.asUser('00000000-0000-4000-8000-000000000011','select id,parent_id from public.post_comments where post_id=$1',[pid]);
 assert.ok(rows.some(r=>r.id===reply&&r.parent_id===root));assert.ok(rows.some(r=>r.id===child&&r.parent_id===reply));assert.equal(rows.filter(r=>r.id===reply).length,1);
 assert.equal((await comment(c,uuidPost(102),{body:'Parent bukan pada post ini',operation:op(),parent:root})).status,404);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await blocked(postPath(pid))).status,404);
 assert.equal((await comment(blocked,pid,{body:'Tidak boleh',operation:op(),terms:'yes'})).status,404);
 const pending=client();await login(pending,'pending@example.invalid');assert.equal((await comment(pending,pid,{body:'Pending',operation:op(),terms:'yes'})).status,404);
 assert.equal((await comment(c,pid,{body:'CSRF',operation:op()},{origin:'https://bad.example.invalid'})).status,403);
});

test('comment pagination is bounded, stable and does not expose blocked parents',async()=>{
 const approved='00000000-0000-4000-8000-000000000011',pid=uuidPost(103);
 for(let i=0;i<33;i++)await fixture.stage.asUser(approved,'insert into public.post_comments(id,post_id,body) values($1,$2,$3)',[op(),pid,'Halaman komentar '+i]);
 const c=client();await login(c,'approved@example.invalid');
 const page=await c(postPath(pid));assert.equal(page.status,200);
 const html=await page.text();assert.equal((html.match(/id="comment-/g)||[]).length,30);
 const older=html.match(/href="(\?before=[^"]+)"[^>]*>Muat komentar lebih lama/);assert.ok(older);
 const next=await c(postPath(pid)+older[1].replaceAll('&amp;','&'));assert.equal(next.status,200);
 const beforeIds=new Set([...html.matchAll(/id="comment-([0-9a-f-]+)"/g)].map(x=>x[1]));
 const afterIds=[...(await next.text()).matchAll(/id="comment-([0-9a-f-]+)"/g)].map(x=>x[1]);assert.equal(afterIds.length,3);assert.ok(afterIds.every(id=>!beforeIds.has(id)));
});

test('like and bookmark desired state idempotent, scoped to user, protected by quota/RLS',async()=>{
 const c=client();await login(c,'approved@example.invalid');const pid=uuidPost(100);
 const react=(client,kind,desired,extra={})=>submit(client,postPath(pid)+'?/reaction',{kind,desired},extra);
 assert.equal((await react(c,'like','yes')).status,303);assert.equal((await react(c,'like','yes')).status,303);
 assert.equal((await react(c,'bookmark','yes')).status,303);assert.equal((await react(c,'bookmark','yes')).status,303);
 const own='00000000-0000-4000-8000-000000000011';
 const ownMetrics=async()=> (await fixture.stage.asUser(own,'select * from public.fam_post_metrics($1::uuid[])',[[pid]]))[0];
 let metric=await ownMetrics();assert.equal(Number(metric.likes),1);assert.equal(metric.liked,true);assert.equal(metric.bookmarked,true);
 const friend=client();await login(friend,'friend@example.invalid');
 assert.equal((await react(friend,'like','no')).status,303);assert.equal((await react(friend,'bookmark','no')).status,303);
 metric=await ownMetrics();assert.equal(metric.liked,true);assert.equal(metric.bookmarked,true);
 const friendMetrics=(await fixture.stage.asUser('00000000-0000-4000-8000-000000000015','select * from public.fam_post_metrics($1::uuid[])',[[pid]]))[0];
 assert.equal(friendMetrics.liked,false);assert.equal(friendMetrics.bookmarked,false);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await react(blocked,'like','yes')).status,404);
 const pending=client();await login(pending,'pending@example.invalid');assert.equal((await react(pending,'bookmark','yes')).status,404);
 await fixture.stage.setQuotaMode(3);
 try{assert.equal((await react(friend,'like','yes')).status,429);assert.equal((await react(c,'like','no')).status,303);}finally{await fixture.stage.setQuotaMode(0);}
 assert.equal((await react(c,'bookmark','no')).status,303);metric=await ownMetrics();assert.equal(metric.liked,false);assert.equal(metric.bookmarked,false);
 assert.equal((await react(c,'bookmark','yes',{origin:'https://bad.example.invalid'})).status,403);
});

const memberId=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const profilePath=n=>'/profile/'+memberId(n);
const profilePhoto=(n,kind)=>'/media/profile/'+memberId(n)+'/'+kind;
test('member directory scoped by RLS, bounded search and page, server verified badge',async()=>{
 assert.equal((await client()('/directory')).status,303);
 const c=client();await login(c,'approved@example.invalid');
 const list=await c('/directory');assert.equal(list.status,200);privateHeaders(list);
 const html=await list.text();assert.doesNotMatch(html,/synthetic-discard-only|signedURL|storage\/v1\/object\/sign/);assert.equal((html.match(/class="member-row"/g)||[]).length,20);assert.match(html,/Super Admin/);assert.doesNotMatch(html,/Salim \(uji\)|Hasan \(uji\)|Fulan \(uji\)|example\.invalid/);
 const next=await c('/directory?page=1');assert.equal(next.status,200);
 const links=[...html.matchAll(/href="\/profile\/([a-f0-9-]+)"/g)].map(m=>m[1]);
 const nextLinks=[...(await next.text()).matchAll(/href="\/profile\/([a-f0-9-]+)"/g)].map(m=>m[1]);
 assert.ok(nextLinks.length>0&&nextLinks.every(id=>!links.includes(id)));
 const byHandle=await(await c('/directory?q=%40amin')).text();assert.match(byHandle,/Amin \(uji\)/);assert.match(byHandle,/src="\/media\/profile\//);assert.equal((byHandle.match(/class="member-row"/g)||[]).length,1);
 const byCity=await(await c('/directory?q=Banyumas')).text();assert.match(byCity,/Banyumas/);assert.equal((byCity.match(/class="member-row"/g)||[]).length,12);
 const byYear=await(await c('/directory?q=2020&filter=graduation')).text();assert.match(byYear,/Lulus 2020/);assert.equal((byYear.match(/class="member-row"/g)||[]).length,20);
 assert.equal((await c('/directory?page=999')).status,400);
 const pending=client();await login(pending,'pending@example.invalid');assert.equal((await pending('/directory')).status,403);
 const outside=client();await login(outside,'outside@example.invalid');assert.equal((await outside('/directory')).status,403);
});

test('profile and avatar/banner: approved visible, unapproved/blocked/outside denied by RLS',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const own=await c(profilePath(11));assert.equal(own.status,200);privateHeaders(own);const html=await own.text();
 assert.match(html,/Bio uji/);assert.doesNotMatch(html,/synthetic-discard-only|signedURL|storage\/v1\/object\/sign/);assert.match(html,/Edit profil/);assert.match(html,/Data khusus pengujian Amin/);assert.doesNotMatch(html,/Super Admin|Salim \(uji\)|Fulan \(uji\)|example\.invalid/);
 const admin=await(await c(profilePath(1000))).text();assert.match(admin,/Super Admin/);assert.doesNotMatch(admin,/Edit profil/);
 for(const target of [12,13,14])assert.equal((await c(profilePath(target))).status,404);
 const approved=client();await login(approved,'friend@example.invalid');assert.equal((await approved(profilePath(11))).status,200);
 const before=fixture.counts['storage.get']||0;
 for(const kind of ['avatar','banner']){
  const r=await approved(profilePhoto(11,kind));assert.equal(r.status,200);assert.match(r.headers.get('cache-control'),/no-store/);
  const bytes=Buffer.from(await r.arrayBuffer());assert.equal(bytes.toString('ascii',8,12),'WEBP');
 }
 assert.equal(fixture.counts['storage.get'],before+2);
 for(const email of ['second@example.invalid','pending@example.invalid','outside@example.invalid']){
  const denied=client();await login(denied,email);
  assert.equal((await denied(profilePhoto(11,'avatar'))).status,404);
  assert.equal((await denied(profilePhoto(11,'banner'))).status,404);
 }
 assert.equal((await client()(profilePhoto(11,'avatar'))).status,401);
 assert.equal(fixture.counts['storage.get'],before+2);
 assert.equal((await approved(profilePhoto(11,'avatar'),{method:'HEAD'})).status,405);
 fixture.revoke('friend@example.invalid');assert.equal((await approved(profilePhoto(11,'avatar'))).status,401);
});

test('own profile edit and pin enforce terms, identity, badge and DB constraints',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const fields={display_name:'Amin Baru (uji)',nickname:'Amin',mention_handle:'amin_baru',bio:'Pembaruan bio sintetis',city:'Jepara',profession:'Guru uji',cohort_number:'12',graduation_year:'2020',gender:'male',whatsapp_number:'',terms:'yes',status:'approved',management_role:'super_admin',user_id:memberId(12),pinned_post_id:uuidPost(200)};
 assert.equal((await submit(c,profilePath(12)+'?/edit',fields)).status,404);
 // Visible but different account; edit still prohibited.
 assert.equal((await submit(c,profilePath(1000)+'?/edit',fields)).status,403);
 assert.equal((await submit(c,profilePath(11)+'?/edit',{...fields,mention_handle:'salim'})).status,409);
 assert.equal((await submit(c,profilePath(11)+'?/edit',{...fields,graduation_year:'3000'})).status,400);
 assert.equal((await submit(c,profilePath(11)+'?/edit',fields,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(c,profilePath(11)+'?/edit',fields)).status,303);
 const row=(await fixture.stage.asUser(memberId(11),'select display_name,mention_handle,status,pinned_post_id from public.memberships where user_id=$1 and school_id=$2',[memberId(11),'7612b62c-9db4-46a8-8fb2-77be080e25d1']))[0];
 assert.equal(row.display_name,fields.display_name);assert.equal(row.mention_handle,fields.mention_handle);assert.equal(row.status,'approved');assert.equal(row.pinned_post_id,null);
 const role=(await fixture.stage.asUser(memberId(11),"select public.fam_management_role('7612b62c-9db4-46a8-8fb2-77be080e25d1') as role"))[0];assert.equal(role.role,null);
 assert.equal((await submit(c,profilePath(11)+'?/pin',{id:uuidPost(200)})).status,403);
 assert.equal((await submit(c,profilePath(11)+'?/pin',{id:uuidPost(100)})).status,303);
 const page=await(await c(profilePath(11))).text();assert.match(page,/Disematkan/);
 assert.equal((page.replace(/<!--[\s\S]*?-->/g,'').match(/<p class="post-body(?: [^"]*)?">Data khusus pengujian Amin \(uji\)<\/p>/g)||[]).length,1);
 assert.equal((await submit(c,profilePath(11)+'?/pin',{id:''})).status,303);
 assert.doesNotMatch(await(await c(profilePath(11))).text(),/📌 Disematkan/);
});
test('saved view lists only own visible bookmarks; removal hides bookmark again',async()=>{
 const c=client();await login(c,'approved@example.invalid');const pid=uuidPost(100);
 assert.equal((await submit(c,postPath(pid)+'?/reaction',{kind:'bookmark',desired:'yes'})).status,303);
 const res=await c('/saved');assert.equal(res.status,200);privateHeaders(res);const html=await res.text();assert.match(html,/Data khusus pengujian Amin/);
 const friend=client();await login(friend,'friend@example.invalid');assert.doesNotMatch(await(await friend('/saved')).text(),/Data khusus pengujian Amin/);
 assert.equal((await submit(c,postPath(pid)+'?/reaction',{kind:'bookmark',desired:'no'})).status,303);
 assert.doesNotMatch(await(await c('/saved')).text(),/Data khusus pengujian Amin/);
 const pending=client();await login(pending,'pending@example.invalid');assert.equal((await pending('/saved')).status,403);
});

const room=n=>'/inbox/'+memberId(n);
const inboxSend=(c,n,body,operation=op(),fields={},headers={})=>submit(c,room(n)+'?/send',{body,operation,terms:'yes',...fields},headers);
const directRead=async(id,peer,before=null)=>(await fixture.stage.asUser(memberId(id),'select public.fam_dm_read($1::uuid,$2::uuid,$3::bigint) as value',['7612b62c-9db4-46a8-8fb2-77be080e25d1',memberId(peer),before]))[0].value;
test('private direct messages: text/emoji, duplicate-safe, no preview leaks, sender scoped',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const operation=op(),msg='Pesan pribadi sintetis 😀 <script>alert(1)</script>';
 const r=await inboxSend(a,15,msg,operation,{sender_id:memberId(12),recipient_id:memberId(12)});
 assert.equal(r.status,303);assert.equal(r.headers.get('location'),room(15));
 for(const retry of await Promise.all([inboxSend(a,15,msg,operation),inboxSend(a,15,msg,operation)]))assert.equal(retry.status,303);
 assert.equal((await inboxSend(a,15,'berbeda',operation)).status,409);
 const records=await directRead(11,15);assert.equal(records.filter(x=>x.body===msg).length,1);assert.equal(records[0].sender_id,memberId(11));
 const thread=await a(room(15));assert.equal(thread.status,200);privateHeaders(thread);
 const html=await thread.text();assert.match(html,/Pesan pribadi sintetis 😀/);assert.doesNotMatch(html,/<script>alert\(1\)<\/script>|access_token|refresh_token/);
 assert.doesNotMatch(await(await a('/inbox')).text(),/Pesan pribadi sintetis/);
 const friend=client();await login(friend,'friend@example.invalid');const received=await friend(room(11));assert.equal(received.status,200);assert.match(await received.text(),/Pesan pribadi sintetis 😀/);
 const other=client();await login(other,'second@example.invalid');const unrelated=await other(room(15));assert.equal(unrelated.status,200);assert.doesNotMatch(await unrelated.text(),/Pesan pribadi sintetis/);
 assert.equal((await other(room(11))).status,404);
 assert.equal((await inboxSend(other,11,'blocked')).status,404);
 for(const email of ['pending@example.invalid','outside@example.invalid']){
  const denied=client();await login(denied,email);assert.equal((await denied('/inbox')).status,403);assert.equal((await denied(room(11))).status,404);
  assert.equal((await inboxSend(denied,11,'denied')).status,404);
 }
 assert.equal((await inboxSend(a,15,'data:image/png;base64,sample')).status,400);
 assert.equal((await inboxSend(a,15,'x'.repeat(2001))).status,400);
 assert.equal((await inboxSend(a,15,'CSRF',op(),{},{origin:'https://bad.example.invalid'})).status,403);
 await assert.rejects(fixture.stage.asUser(memberId(1000),'select * from fam_private.direct_messages'),/permission denied/i);
});
test('unread count is recipient scoped; no read mutation on GET, valid read acknowledgment only',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 await inboxSend(a,15,'Belum dibaca uji');
 const records=await directRead(11,15);const newest=records[0].id;
 const friend=client();await login(friend,'friend@example.invalid');
 const unread=async()=>Number((await fixture.stage.asUser(memberId(15),"select public.fam_dm_unread('7612b62c-9db4-46a8-8fb2-77be080e25d1') as value"))[0].value);
 const before=await unread();assert.ok(before>=1);
 await friend(room(11));assert.equal(await unread(),before);
 assert.equal((await submit(friend,room(11)+'/read',{through:String(newest)},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(friend,room(11)+'/read',{through:'999999'})).status,400);
 assert.equal((await submit(friend,room(11)+'/read',{through:String(newest)})).status,204);assert.equal(await unread(),0);
 const list=await(await friend('/inbox')).text();assert.match(list,/0 pesan belum dibaca/);
});
test('deletion for self vs everyone, report only selected incoming evidence, sender-only withdrawal',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 await inboxSend(a,15,'Hapus untuk saya saja uji');
 let mid=(await directRead(11,15))[0].id;
 assert.equal((await submit(friend,room(11)+'?/remove',{mid:String(mid),scope:'all',confirm:'yes'})).status,403);
 assert.equal((await submit(friend,room(11)+'?/remove',{mid:String(mid),scope:'self',confirm:'yes'})).status,303);
 assert.ok(!(await directRead(15,11)).some(x=>x.id===mid));assert.ok((await directRead(11,15)).some(x=>x.id===mid));
 const operation=op();await inboxSend(a,15,'Pesan bukti sintetik',operation);
 mid=(await directRead(11,15))[0].id;
 assert.equal((await submit(a,room(15)+'?/report',{mid:String(mid),reason:'Alasan laporan uji'})).status,403);
 const report=await submit(friend,room(11)+'?/report',{mid:String(mid),reason:'Alasan laporan uji sintetis'});assert.equal(report.status,200);
 assert.equal((await submit(a,room(15)+'?/remove',{mid:String(mid),scope:'all',confirm:'yes'})).status,303);
 for(const [id,peer] of [[11,15],[15,11]]){const m=(await directRead(id,peer)).find(r=>r.id===mid);assert.equal(m.body,'Pesan telah dihapus');assert.equal(m.deleted_for_all,true);}
 assert.equal((await inboxSend(a,15,'Pesan bukti sintetik',operation)).status,409);
 const reports=(await fixture.stage.asUser(memberId(1000),"select public.fam_dm_reports_pending('7612b62c-9db4-46a8-8fb2-77be080e25d1') as value"))[0].value;
 assert.ok(reports.some(r=>r.body==='Pesan bukti sintetik'));assert.ok(reports.every(r=>r.body!=='Belum dibaca uji'));
});
test('chat quota, rate, block/unblock and session revocation enforce existing policies',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 await fixture.stage.setQuotaMode(3);
 try{assert.equal((await inboxSend(a,15,'Quota denied')).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 assert.equal((await submit(a,room(15)+'?/block',{confirm:'yes'})).status,303);
 const prefs=await(await a('/inbox/preferences')).text();assert.match(prefs,/Ukasyah/);
 assert.equal((await a(room(15))).status,404);
 const friend=client();await login(friend,'friend@example.invalid');assert.equal((await friend(room(11))).status,404);
 assert.equal((await submit(a,'/inbox/preferences?/remove',{target:memberId(15),kind:'block'})).status,303);
 assert.equal((await a(room(15))).status,200);
 fixture.revoke('approved@example.invalid');assert.equal((await a(room(15))).status,303);
 const after=client();await login(after,'approved@example.invalid');
 const before=(await directRead(11,15)).length;
 let sent=0;
 for(let i=0;i<21;i++){const r=await inboxSend(after,15,'Rate '+i);if(r.status===429)break;assert.equal(r.status,303);sent++;}
 assert.ok(sent<21);assert.ok((await directRead(11,15)).length<=before+20);
});

test('management gate, summary cards and direct route/action denial',async()=>{
 const s='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 for(const email of ['approved@example.invalid','pending@example.invalid','outside@example.invalid']){
  const c=client();await login(c,email);
  assert.equal((await c('/admin?view=pending')).status,403);
  assert.equal((await submit(c,'/admin?/act',{kind:'roles',id:memberId(11),decision:'super_admin',reason:'forged role attempt',confirm:'yes',role:'super_admin'})).status,403);
 }
 const m=client();await login(m,'directory2@example.invalid');
 const summary=await m('/admin');privateHeaders(summary);assert.equal(summary.status,200);
 const html=await summary.text();assert.match(html,/Moderator Center/);assert.doesNotMatch(html,/href="\?view=pending"|href="\?view=roles"|href="\?view=approved"/);
 for(const view of ['pending','approved','recent','audit','roles','alerts'])assert.equal((await m('/admin?view='+view)).status,403);
 assert.equal((await submit(m,'/admin?/act',{kind:'pending',id:memberId(1099),decision:'approved',confirm:'yes'})).status,403);
 const a=client();await login(a,'directory0@example.invalid');const r=await a('/admin');assert.equal(r.status,200);privateHeaders(r);
 const page=await r.text();assert.match(page,/Super Admin Center/);assert.match(page,/href="\?view=pending"/);assert.match(page,/href="\?view=approved"/);assert.match(page,/href="\?view=recent"/);
 assert.match(await (await a('/profile/'+memberId(1000))).text(),/Pusat Pengelolaan FAM/);
 for(const view of ['pending','approved','recent','roles','resolved','audit','alerts','posts','comments','profiles','messages'])assert.equal((await a('/admin?view='+view)).status,200,view);
 assert.equal((await a('/admin?view=roles&page=99999')).status,400);
 assert.equal((await submit(a,'/admin?/act',{kind:'pending',id:memberId(1099),decision:'approved',confirm:'yes'},{origin:'https://bad.example.invalid'})).status,403);
 await assert.rejects(fixture.stage.asUser(memberId(1000),'select public.fam_management_summary($1::uuid)',['10000000-0000-0000-0000-000000000002']),/Forbidden/);
 await assert.rejects(fixture.stage.asUser(memberId(11),'select * from public.fam_pending($1::uuid,0)',[s]),/Forbidden/);
});
test('management registration alerts and decision isolated to approved administrator',async()=>{
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const a=client();await login(a,'directory0@example.invalid');
 const admin=client();await login(admin,'directory1@example.invalid');
 const readAlerts=id=>fixture.stage.asUser(memberId(id),'select id,read_at,registration_status from public.fam_registration_notifications where school_id=$1',[sid]);
 const alerts=await readAlerts(1000),other=await readAlerts(1001);
 assert.equal(alerts.length,1);assert.equal(other.length,1);assert.equal((await readAlerts(1002)).length,0);
 const html=await(await a('/admin?view=alerts')).text();assert.match(html,/Pendaftaran menunggu pemeriksaan/);assert.doesNotMatch(html,/applicant_id|applicant@example.invalid/);
 assert.equal((await submit(a,'/admin?/act',{kind:'alerts',id:other[0].id,decision:'read',confirm:'yes'})).status,303);assert.equal((await readAlerts(1001))[0].read_at,null);
 assert.equal((await submit(a,'/admin?/act',{kind:'alerts',id:alerts[0].id,decision:'read',confirm:'yes'})).status,303);assert.ok((await readAlerts(1000))[0].read_at);
 assert.match(await(await admin('/admin?view=pending')).text(),/Calon alumni uji/);
 assert.equal((await submit(admin,'/admin?/act',{kind:'pending',id:memberId(1099),decision:'approved',confirm:'yes'})).status,303);
 assert.doesNotMatch(await(await admin('/admin?view=pending')).text(),/Calon alumni uji/);
 const membership=await fixture.stage.asUser(memberId(1099),'select status from public.memberships where school_id=$1 and user_id=$2',[sid,memberId(1099)]);assert.equal(membership[0].status,'approved');
});
test('role change audit: admin cannot escalate; super admin scoped actions',async()=>{
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const a=client();await login(a,'directory0@example.invalid');
 const admin=client();await login(admin,'directory1@example.invalid');assert.equal((await admin('/admin?view=audit')).status,403);
 const role=async(id)=>(await fixture.stage.asUser(memberId(id),'select public.fam_management_role($1) as role',[sid]))[0].role;
 const form={kind:'roles',id:memberId(1003),decision:'super_admin',reason:'Skenario izin sintetis',confirm:'yes'};
 assert.equal((await submit(admin,'/admin?/act',form)).status,403);assert.equal(await role(1003),null);
 assert.equal((await submit(a,'/admin?/act',{...form,id:memberId(1000),decision:'member'})).status,403);
 assert.equal((await submit(a,'/admin?/act',{...form,decision:'moderator'})).status,303);assert.equal(await role(1003),'moderator');
 assert.match(await(await a('/admin?view=audit')).text(),/Skenario izin sintetis/);
 assert.equal((await submit(a,'/admin?/act',{...form,decision:'member'})).status,303);assert.equal(await role(1003),null);
});
test('moderation only selected reported DM, cannot browse general Inbox or raw messages',async()=>{
 const s='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const m=client();await login(m,'directory2@example.invalid');
 const result=await m('/admin?view=messages');assert.equal(result.status,200);privateHeaders(result);const html=await result.text();
 assert.match(html,/Pesan bukti sintetik/);assert.doesNotMatch(html,/Belum dibaca uji|Hapus untuk saya saja uji/);
 const reports=(await fixture.stage.asUser(memberId(1002),'select public.fam_dm_reports_pending($1) as value',[s]))[0].value;
 const id=reports.find(r=>r.body==='Pesan bukti sintetik').id;
 assert.equal((await submit(m,'/admin?/act',{kind:'messages',id:String(id),decision:'remove',confirm:'yes'})).status,400);
 assert.equal((await submit(m,'/admin?/act',{kind:'messages',id:String(id),decision:'resolve',confirm:'yes'})).status,303);
 assert.doesNotMatch(await(await m('/admin?view=messages')).text(),/Pesan bukti sintetik/);
 await assert.rejects(fixture.stage.asUser(memberId(1002),'select * from fam_private.direct_messages'),/permission denied/i);
});

test('bulletin and agenda scoped read/admin CRUD, validated WIB, terms and CSRF',async()=>{
 const a=client();await login(a,'directory0@example.invalid');
 const ordinary=client();await login(ordinary,'approved@example.invalid');
 const mod=client();await login(mod,'directory2@example.invalid');
 const form={title:'Pengumuman sintetis',body:'Isi pengumuman uji',terms:'yes'};
 for(const c of [ordinary,mod])assert.equal((await submit(c,'/bulletin/announcement?/save',form)).status,403);
 assert.equal((await submit(a,'/bulletin/announcement?/save',form,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(a,'/bulletin/announcement?/save',form)).status,303);
 const s='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const rows=await fixture.stage.asUser(memberId(1000),"select id,title from public.fam_announcements where school_id=$1 and title=$2",[s,form.title]);
 assert.equal(rows.length,1);const id=rows[0].id;
 const visible=await ordinary('/bulletin/announcement');privateHeaders(visible);const visibleText=await visible.text();assert.match(visibleText,/Pengumuman sintetis/);assert.doesNotMatch(visibleText,/Pengumuman sekolah lain/);
 assert.equal((await submit(a,'/bulletin/announcement?/save',{...form,id:memberId(8100),title:'forged cross-school'})).status,409);
 for(const email of ['pending@example.invalid','outside@example.invalid']){const c=client();await login(c,email);assert.equal((await c('/bulletin/announcement')).status,403);}
 assert.equal((await submit(ordinary,'/bulletin/announcement?/save',{...form,id,title:'forged'})).status,403);
 assert.equal((await submit(mod,'/bulletin/announcement?/remove',{id,scope:'entry',confirm:'yes'})).status,403);
 assert.equal((await submit(a,'/bulletin/announcement?/save',{...form,id,title:'Pengumuman diedit uji'})).status,303);
 assert.match(await(await ordinary('/bulletin/announcement')).text(),/Pengumuman diedit uji/);
 const event={title:'Agenda sintetis',body:'Agenda uji',location:'Jepara',starts_at:'2028-01-02T10:00',ends_at:'2028-01-02T11:30',terms:'yes'};
 assert.equal((await submit(a,'/bulletin/agenda?/save',{...event,starts_at:'2028-02-31T10:00'})).status,400);
 assert.equal((await submit(a,'/bulletin/agenda?/save',{...event,ends_at:'2028-01-02T09:00'})).status,400);
 assert.equal((await submit(a,'/bulletin/agenda?/save',event)).status,303);
 assert.match(await(await ordinary('/bulletin/agenda')).text(),/Agenda sintetis/);
 assert.doesNotMatch(await(await ordinary('/bulletin/agenda?past=yes')).text(),/Agenda sintetis/);
 assert.equal((await submit(a,'/bulletin/agenda?/save',{...event,title:'Agenda lampau uji',starts_at:'2020-01-01T08:00',ends_at:''})).status,303);
 assert.match(await(await ordinary('/bulletin/agenda?past=yes')).text(),/Agenda lampau uji/);
});
test('bulletin private Worker photo upload, compare-and-swap, scoped read and deletion',async()=>{
 const {readFile}=await import('node:fs/promises');
 const a=client();await login(a,'directory0@example.invalid');
 const u=client();await login(u,'approved@example.invalid');
 const m=client();await login(m,'directory2@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const rows=await fixture.stage.asUser(memberId(1000),"select id,photo_key from public.fam_announcements where school_id=$1 and title='Pengumuman diedit uji'",[sid]);
 const id=rows[0].id,path='/media/bulletin/announcement/'+id;
 const bytes=await readFile(new URL('./media/portrait.webp',import.meta.url));
 const upload=(c,key='',headers={},body=bytes)=>c(path+'?previous='+key,{method:'PUT',headers:{origin,'content-type':'image/webp',...headers},body});
 const putBefore=fixture.counts['bucket.put']||0;
 await fixture.stage.setQuotaMode(3);try{assert.equal((await upload(a)).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 assert.equal((await upload(u)).status,403);assert.equal((await upload(m)).status,403);
 assert.equal((await upload(a,'',{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await upload(a,'',{},Buffer.alloc(80))).status,415);
 assert.equal(fixture.counts['bucket.put']||0,putBefore);
 const r=await upload(a);assert.equal(r.status,201);
 const getKey=async()=>(await fixture.stage.asUser(memberId(1000),"select photo_key from public.fam_announcements where id=$1",[id]))[0].photo_key;
 const key=await getKey();assert.ok(key);assert.equal((await upload(a)).status,409);
 const read=await u(path+'/'+key);assert.equal(read.status,200);assert.match(read.headers.get('cache-control'),/private, no-store/);assert.match(read.headers.get('x-robots-tag'),/noindex/);assert.equal(read.headers.get('content-type'),'image/webp');assert.deepEqual(Buffer.from(await read.arrayBuffer()),bytes);
 assert.match(await(await u('/bulletin/announcement')).text(),new RegExp(path+'/'+key));
 const outside=client();await login(outside,'outside@example.invalid');
 assert.equal((await outside(path+'/'+key)).status,404);assert.equal((await client()(path+'/'+key)).status,401);
 assert.equal((await submit(u,'/bulletin/announcement?/remove',{id,key,scope:'photo',confirm:'yes'})).status,403);
 assert.equal((await upload(a,key)).status,201);const newer=await getKey();assert.notEqual(newer,key);assert.equal((await u(path+'/'+key)).status,404);
 assert.equal((await submit(a,'/bulletin/announcement?/remove',{id,key,scope:'photo',confirm:'yes'})).status,409);
 assert.equal((await submit(a,'/bulletin/announcement?/remove',{id,key:newer,scope:'photo',confirm:'yes'})).status,303);
 assert.equal(await getKey(),null);assert.equal((await u(path+'/'+newer)).status,404);
 assert.equal((await submit(a,'/bulletin/announcement?/remove',{id,scope:'entry',confirm:'yes'})).status,303);
 assert.doesNotMatch(await(await u('/bulletin/announcement')).text(),/Pengumuman diedit uji/);
});

test('post photo-only and comment photo reply through actual immutable media Worker; retries safe',async()=>{
 const {readFile}=await import('node:fs/promises');
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const blocked=client();await login(blocked,'second@example.invalid');
 const bytes=await readFile(new URL('./media/portrait.webp',import.meta.url));
 const otherPhoto=await readFile(new URL('./media/square.webp',import.meta.url));
 const postOp=op(),sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const multipart=(c,path,fields,photo=bytes)=>{const f=new FormData();for(const [k,v] of Object.entries(fields))f.set(k,v);f.set('photo',new Blob([photo],{type:'image/webp'}),'test.webp');return c(path,{method:'POST',headers:{origin},body:f});};
 const fields={operation:postOp,body:'',audience:'private',terms:'yes'};
 const before=fixture.counts['bucket.put']||0;
 assert.equal((await multipart(a,'/feed?/publish',fields)).status,303);
 const posts=await fixture.stage.asUser(memberId(11),'select id,body,photo_attached from public.posts where web_submission_id=$1',[postOp]);
 assert.equal(posts.length,1);assert.equal(posts[0].body,'Foto');assert.equal(posts[0].photo_attached,true);const id=posts[0].id;
 assert.equal((await multipart(a,'/feed?/publish',fields)).status,303);assert.equal(fixture.counts['bucket.put'],before+1);
 assert.equal((await multipart(a,'/feed?/publish',fields,otherPhoto)).status,409);assert.equal(fixture.counts['bucket.put'],before+1);
 const media='/media/photo/'+id;
 const read=await friend(media);assert.equal(read.status,200);assert.deepEqual(Buffer.from(await read.arrayBuffer()),bytes);assert.match(read.headers.get('cache-control'),/private, no-store/);
 assert.equal((await blocked(media)).status,404);
 const put=(c,path,data=bytes,headers={})=>c(path,{method:'PUT',headers:{origin,'content-type':'image/webp',...headers},body:data});
 assert.equal((await put(friend,media)).status,403);
 assert.equal((await put(a,media,bytes,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await put(a,media,Buffer.alloc(80))).status,415);
 assert.equal((await put(a,media,Buffer.alloc(401*1024))).status,413);
 assert.equal((await put(a,media,otherPhoto)).status,409);
 await fixture.stage.setQuotaMode(3);try{assert.equal((await put(a,media)).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 const parent=op(),comment=op();
 assert.equal((await submit(a,'/app/post/'+id+'?/comment',{operation:parent,parent:'',body:'Komentar induk uji',terms:'yes'})).status,303);
 const commentFields={operation:comment,parent,body:'',terms:'yes'};
 const cBefore=fixture.counts['bucket.put'];
 assert.equal((await multipart(friend,'/app/post/'+id+'?/comment',commentFields,otherPhoto)).status,303);
 assert.equal((await multipart(friend,'/app/post/'+id+'?/comment',commentFields,otherPhoto)).status,303);
 assert.equal(fixture.counts['bucket.put'],cBefore+1);
 const cRow=(await fixture.stage.asUser(memberId(15),'select id,parent_id,body,photo_attached from public.post_comments where id=$1',[comment]))[0];
 assert.equal(cRow.parent_id,parent);assert.equal(cRow.body,'📷 Foto belum tersedia');assert.equal(cRow.photo_attached,true);
 const photoPath='/media/comment/'+comment;assert.equal((await blocked(photoPath)).status,404);
 const cr=await a(photoPath);assert.equal(cr.status,200);assert.deepEqual(Buffer.from(await cr.arrayBuffer()),otherPhoto);
 assert.equal((await put(a,photoPath,otherPhoto)).status,403);
 const html=await(await a('/app/post/'+id)).text();assert.match(html,new RegExp(photoPath));assert.doesNotMatch(html,/Foto komentar masih dalam tahap integrasi/);
 const pending=client();await login(pending,'pending@example.invalid');assert.equal((await pending(photoPath)).status,404);
 const outside=client();await login(outside,'outside@example.invalid');assert.equal((await outside(photoPath)).status,404);
 assert.equal((await client()(photoPath)).status,401);
 // Moderation tombstones an existing comment and hides attachment through real RLS/Worker.
 await fixture.stage.asUser(memberId(11),'select public.fam_report_comment($1,$2)',[comment,'Foto komentar uji dilaporkan']);
 const reports=await fixture.stage.asUser(memberId(1002),'select * from public.fam_pending_comment_reports($1)',[sid]);
 const report=reports.find(r=>r.comment_id===comment);assert.ok(report);
 await fixture.stage.asUser(memberId(1002),'select public.fam_act_comment_report($1,$2,$3)',[sid,report.id,'remove']);
 assert.equal((await a(photoPath)).status,404);
});

test('profile avatar/banner upload uses own fixed private Storage path, actual RLS and quota',async()=>{
 const {readFile}=await import('node:fs/promises');
 const portrait=await readFile(new URL('./media/portrait.webp',import.meta.url)),landscape=await readFile(new URL('./media/landscape.webp',import.meta.url)),square=await readFile(new URL('./media/square.webp',import.meta.url));
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const blocked=client();await login(blocked,'second@example.invalid');
 const path=(id,kind)=>'/media/profile/'+memberId(id)+'/'+kind;
 const send=(c,path,body,headers={})=>c(path,{method:'PUT',headers:{origin,'content-type':'image/webp',...headers},body});
 const before=fixture.counts['storage.put']||0;
 assert.equal((await send(friend,path(11,'avatar'),portrait)).status,403);
 assert.equal((await send(a,path(11,'avatar'),portrait,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await send(a,path(11,'other'),portrait)).status,404);
 assert.equal((await send(a,path(11,'avatar'),Buffer.alloc(80))).status,415);
 assert.equal((await send(a,path(11,'avatar'),Buffer.alloc(50001))).status,413);
 assert.equal((await send(a,path(11,'avatar'),portrait,{'content-type':'text/html'})).status,415);
 for(const [email,id] of [['pending@example.invalid',13],['outside@example.invalid',14]]){
  const c=client();await login(c,email);assert.equal((await send(c,path(id,'avatar'),portrait)).status,403);
 }
 assert.equal(fixture.counts['storage.put']||0,before);
 await fixture.stage.setStorageMode(3);
 try{
  assert.equal((await send(a,path(11,'avatar'),portrait)).status,409);
  const old=await a(path(11,'avatar'));assert.equal(old.status,200);assert.deepEqual(Buffer.from(await old.arrayBuffer()),square);
 }finally{await fixture.stage.setStorageMode(0);}
 assert.equal((await send(a,path(11,'avatar'),portrait)).status,204);
 assert.equal((await send(a,path(11,'banner'),landscape)).status,204);
 for(const [kind,bytes] of [['avatar',portrait],['banner',landscape]]){
  const r=await friend(path(11,kind));assert.equal(r.status,200);assert.deepEqual(Buffer.from(await r.arrayBuffer()),bytes);assert.match(r.headers.get('cache-control'),/private, no-store/);
  assert.equal((await blocked(path(11,kind))).status,404);
  assert.equal((await client()(path(11,kind))).status,401);
 }
 const html=await(await a('/profile/'+memberId(11))).text();assert.match(html,/Edit foto profil/);assert.match(html,/Edit banner/);assert.doesNotMatch(html,/synthetic-discard-only|sb_publishable_fixture_test/);
 assert.doesNotMatch(await(await friend('/profile/'+memberId(11))).text(),/Edit foto profil|Edit banner/);
 await assert.rejects(fixture.stage.asUser(memberId(15),"update storage.objects set metadata='{}'::jsonb where bucket_id='fam-avatars' and name=$1 returning id",[memberId(11)+'/avatar']).then(rows=>{if(!rows.length)throw Error('RLS denied');return rows;}),/RLS denied|row-level security/);
 const newOwner=client();await login(newOwner,'directory0@example.invalid');
 assert.equal((await send(newOwner,path(1000,'avatar')+'?terms=yes',square)).status,204);
 assert.equal((await newOwner(path(1000,'avatar'))).status,200);
 const revoked=client();await login(revoked,'approved@example.invalid');fixture.revoke('approved@example.invalid');assert.equal((await send(revoked,path(11,'avatar'),square)).status,401);
});

test('profile inline discussion uses same real post and nested comment rules, no ordinary profile side fetch',async()=>{
 const f=client();await login(f,'friend@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',profile='/profile/'+memberId(11),postId=memberId(100),discussion=profile+'?discussion='+postId;
 const before=fixture.counts['/rest/v1/post_comments']||0;
 const home=await f(profile);assert.equal(home.status,200);assert.equal(fixture.counts['/rest/v1/post_comments']||0,before);
 const d=await f(discussion);assert.equal(d.status,200);privateHeaders(d);assert.match(await d.text(),/Diskusi postingan/);
 assert.equal((await f(profile+'?discussion='+memberId(200))).status,404);
 const operation=op();
 const r=await submit(f,profile+'?/inlineComment&discussion='+postId,{postId,operation,parent:'',body:'Komentar profil sintetis',terms:'yes'});
 assert.equal(r.status,303);assert.match(r.headers.get('location'),new RegExp('^'+profile.replaceAll('/','\\/')+'\\?'));assert.match(r.headers.get('location'),/discussion=/);
 const row=(await fixture.stage.asUser(memberId(15),'select id,post_id,body from public.post_comments where id=$1',[operation]))[0];assert.equal(row.post_id,postId);
 assert.match(await(await f(discussion)).text(),/Komentar profil sintetis/);
 const reply=op();assert.equal((await submit(f,profile+'?/inlineComment&discussion='+postId,{postId,operation:reply,parent:operation,body:'Balasan profil sintetis',terms:'yes'})).status,303);
 assert.equal((await submit(f,profile+'?/inlineComment&discussion='+postId,{postId,operation:reply,parent:operation,body:'Balasan profil sintetis',terms:'yes'})).status,303);
 assert.equal((await fixture.stage.asUser(memberId(15),'select id from public.post_comments where id=$1',[reply])).length,1);
 assert.equal((await submit(f,profile+'?/inlineComment&discussion='+postId,{postId:memberId(200),operation:op(),parent:'',body:'Pemalsuan',terms:'yes'})).status,404);
 assert.equal((await submit(f,profile+'?/inlineComment&discussion='+postId,{postId,operation:op(),parent:'',body:'CSRF',terms:'yes'},{origin:'https://bad.example.invalid'})).status,403);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await blocked(discussion)).status,404);assert.equal((await submit(blocked,profile+'?/inlineComment&discussion='+postId,{postId,operation:op(),parent:'',body:'blocked',terms:'yes'})).status,404);
});

test('feed chronological keyset/search and optional bounded ranking: no duplicate or blocked results',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const first=await a('/feed');assert.equal(first.status,200);privateHeaders(first);
 const html=await first.text(),keys=html=>[...html.matchAll(/class="post" data-post-id="([^"]+)"/g)].map(x=>x[1]);
 const page1=keys(html);assert.equal(page1.length,20);
 const link=html.match(/href="([^"]+)"[^>]*>Muat postingan lebih lama/);assert.ok(link);
 const next=await a(link[1].replaceAll('&amp;','&'));assert.equal(next.status,200);
 const page2=keys(await next.text());assert.ok(page2.length>0&&page2.length<=20);assert.ok(page2.every(id=>!page1.includes(id)));
 assert.equal((await a('/feed?before=2027-01-01T00%3A00%3A00.123456%2B00%3A00&key='+memberId(100))).status,200);
 assert.equal((await a('/feed?before=bad&key='+memberId(100))).status,400);assert.equal((await a('/feed?mode=unknown')).status,400);
 const before=fixture.counts['/rest/v1/rpc/fam_post_metrics']||0;
 await a('/feed');assert.equal(fixture.counts['/rest/v1/rpc/fam_post_metrics']||0,before+1);
 const ranked=await a('/feed?mode=ranked');assert.equal(ranked.status,200);assert.equal(fixture.counts['/rest/v1/rpc/fam_post_metrics'],before+2);
 assert.deepEqual(keys(await ranked.text()).sort(),page1.sort());
 const opId=op();
 assert.equal((await submit(a,'/feed?/publish',{operation:opId,body:'Cari unik #silaturahim',audience:'private',terms:'yes'})).status,303);
 assert.match(await(await a('/feed?q=unik')).text(),/Cari unik #silaturahim/);
 assert.match(await(await a('/feed?q=%23silaturahim')).text(),/Cari unik #silaturahim/);
 const b=client();await login(b,'second@example.invalid');assert.doesNotMatch(await(await b('/feed?q=unik')).text(),/Cari unik #silaturahim/);
 assert.equal((await a('/feed?q='+encodeURIComponent('x'.repeat(101)))).status,400);
});
test('post management own edit, consent and private transition; report/admin moderation scoped',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const mod=client();await login(mod,'directory2@example.invalid');
 const admin=client();await login(admin,'directory1@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',operation=op();
 assert.equal((await submit(a,'/feed?/publish',{operation,body:'Postingan kelola sintetis',audience:'private',terms:'yes'})).status,303);
 const row=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[operation]))[0],id=row.id,path='/app/post/'+id+'?/manage';
 const dbRows=()=>fixture.stage.asUser(memberId(11),'select body,is_public from public.posts where id=$1',[id]);
 const publicRows=()=>fixture.stage.asUser(memberId(15),'select * from public.fam_public_post($1)',[id]);
 assert.equal((await publicRows()).length,0);
 assert.equal((await submit(friend,path,{kind:'edit',body:'forged'})).status,403);
 assert.equal((await submit(friend,path,{kind:'visibility',audience:'public',publicConsent:'yes'})).status,403);
 assert.equal((await submit(a,path,{kind:'edit',body:'Teks baru sintetis',terms:'yes'},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(a,path,{kind:'edit',body:'Teks baru sintetis',terms:'yes'})).status,303);assert.equal((await dbRows())[0].body,'Teks baru sintetis');
 assert.equal((await submit(a,path,{kind:'visibility',audience:'public'})).status,400);assert.equal((await publicRows()).length,0);
 assert.equal((await submit(a,path,{kind:'visibility',audience:'public',publicConsent:'yes',terms:'yes'})).status,303);assert.equal((await publicRows()).length,1);
 assert.equal((await submit(a,path,{kind:'visibility',audience:'private'})).status,303);assert.equal((await publicRows()).length,0);
 assert.equal((await submit(a,path,{kind:'report',reason:'own'})).status,403);
 assert.equal((await submit(friend,path,{kind:'report',reason:'Laporan postingan uji'})).status,200);
 assert.equal((await submit(friend,path,{kind:'report',reason:'Laporan postingan uji'})).status,200);
 const reports=await fixture.stage.asUser(memberId(1002),'select * from public.fam_reports_pending($1)',[sid]);assert.equal(reports.filter(r=>r.post_id===id).length,1);
 assert.equal((await submit(mod,path,{kind:'delete',confirm:'yes'})).status,403);
 assert.equal((await submit(friend,path,{kind:'delete',confirm:'yes'})).status,403);
 assert.equal((await submit(a,path,{kind:'delete'})).status,400);assert.equal((await dbRows()).length,1);
 assert.equal((await submit(admin,path,{kind:'delete',confirm:'yes'})).status,303);assert.equal((await dbRows()).length,0);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await submit(blocked,'/app/post/'+memberId(100)+'?/manage',{kind:'report',reason:'blocked'})).status,404);
});

test('visibility change never reactivates an old private photo preview consent',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const id=memberId(100),path='/app/post/'+id+'?/manage';
 const [post]=await fixture.stage.asUser(memberId(11),'select status_id,photo_attached,is_public from public.posts where id=$1',[id]);
 assert.equal(post.photo_attached,true);assert.equal(post.is_public,false);
 const status=String(post.status_id);
 const preview=async()=>(await fixture.stage.asUser(memberId(15),'select public.fam_photo_preview_id($1::bigint) as value',[status]))[0].value;
 assert.equal(await preview(),null);
 assert.equal((await fixture.stage.asUser(memberId(11),'select public.fam_set_photo_preview($1,true) as value',[id]))[0].value,true);
 assert.equal(await preview(),id);
 assert.equal((await submit(a,path,{kind:'visibility',audience:'public'})).status,400);assert.equal(await preview(),id);
 assert.equal((await submit(a,path,{kind:'visibility',audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 assert.equal(await preview(),null);
 assert.equal((await fixture.stage.asUser(memberId(15),'select * from public.fam_public_story($1,null)',[id])).length,1);
 assert.equal((await submit(a,path,{kind:'visibility',audience:'private'})).status,303);
 assert.equal(await preview(),null);
 assert.equal((await fixture.stage.asUser(memberId(15),'select * from public.fam_public_story($1,null)',[id])).length,0);
 assert.equal((await a('/media/photo/'+id)).status,200);
});

test('poll create, exact retry, one vote per member, expired and restricted votes',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const blocked=client();await login(blocked,'second@example.invalid');
 const operation=op(),fields={operation,body:'Polling sintetis',audience:'private',terms:'yes',option1:'Jepara',option2:'Banyumas',pollHours:'24'};
 assert.equal((await submit(a,'/feed?/publish',{...fields,option2:'jepara'})).status,400);
 assert.equal((await submit(a,'/feed?/publish',{...fields,pollHours:'999'})).status,400);
 assert.equal((await submit(a,'/feed?/publish',fields)).status,303);
 assert.equal((await submit(a,'/feed?/publish',fields)).status,303);
 assert.equal((await submit(a,'/feed?/publish',{...fields,pollHours:'72'})).status,409);
 assert.equal((await submit(a,'/feed?/publish',{...fields,option2:'Demak'})).status,409);
 const rows=await fixture.stage.asUser(memberId(11),'select id,poll_options from public.posts where web_submission_id=$1',[operation]);assert.equal(rows.length,1);const id=rows[0].id;
 assert.deepEqual(rows[0].poll_options,['Jepara','Banyumas']);
 assert.match(await(await friend('/feed')).text(),/Polling sintetis/);
 const vote='/app/post/'+id+'?/vote';
 assert.equal((await submit(blocked,vote,{choice:'1'})).status,404);
 for(const email of ['pending@example.invalid','outside@example.invalid']){const c=client();await login(c,email);assert.equal((await submit(c,vote,{choice:'1'})).status,404);}
 assert.equal((await submit(friend,vote,{choice:'3'})).status,400);
 assert.equal((await submit(friend,vote,{choice:'1'},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(friend,vote,{choice:'2',voter_id:memberId(11)})).status,303);
 assert.equal((await submit(friend,vote,{choice:'1'})).status,303);
 const result=async(idUser)=>(await fixture.stage.asUser(memberId(idUser),'select * from public.fam_poll_results($1::uuid[])',[[id]]));
 const mine=await result(15);assert.equal(mine.length,1);assert.equal(Number(mine[0].choice),2);assert.equal(Number(mine[0].total),1);assert.equal(mine[0].selected,true);
 assert.equal((await result(11))[0].selected,false);
 assert.equal((await result(12)).length,0);
 assert.match(await(await friend('/app/post/'+id)).text(),/100%/);
 await fixture.stage.setQuotaMode(3);try{assert.equal((await submit(a,vote,{choice:'1'})).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 await fixture.stage.expirePoll(id);
 assert.equal((await submit(a,vote,{choice:'1'})).status,409);
 assert.match(await(await a('/app/post/'+id)).text(),/Selesai/);
});
test('repost and quote private original guarded, no duplicate repost/quote, deleted original tombstone',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const blocked=client();await login(blocked,'second@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',operation=op();
 assert.equal((await submit(a,'/feed?/publish',{operation,body:'Asli privat sintetis istimewa',audience:'private',terms:'yes'})).status,303);
 const id=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[operation]))[0].id;
 const path='/app/post/'+id+'?/share',repostOp=op(),quoteOp=op();
 assert.equal((await submit(blocked,path,{operation:op(),kind:'repost',terms:'yes'})).status,404);
 assert.equal((await submit(friend,path,{operation:op(),kind:'repost',terms:'yes'},{origin:'https://bad.example.invalid'})).status,403);
 const r=await submit(friend,path,{operation:repostOp,kind:'repost',terms:'yes'});assert.equal(r.status,303);const repost=r.headers.get('location').split('/').at(-1);
 const again=await submit(friend,path,{operation:op(),kind:'repost',terms:'yes'});assert.equal(again.status,303);assert.equal(again.headers.get('location'),r.headers.get('location'));
 assert.equal((await submit(friend,path,{operation:quoteOp,kind:'quote',body:'Kutipan sintetis',terms:'yes'})).status,303);
 assert.equal((await submit(friend,path,{operation:quoteOp,kind:'quote',body:'Kutipan sintetis',terms:'yes'})).status,303);
 assert.equal((await submit(friend,path,{operation:quoteOp,kind:'quote',body:'Kutipan diganti',terms:'yes'})).status,409);
 const rows=await fixture.stage.asUser(memberId(15),'select id,is_repost,body,is_public from public.posts where original_post_id=$1 and author_id=$2',[id,memberId(15)]);
 assert.equal(rows.length,2);assert.ok(rows.every(r=>r.is_public===false));assert.ok(rows.some(r=>r.is_repost&&r.body===''));
 const own=await(await friend('/app/post/'+repost)).text();assert.match(own,/Asli privat sintetis istimewa/);
 const denied=await(await blocked('/app/post/'+repost)).text();assert.match(denied,/Postingan asli tidak tersedia/);assert.doesNotMatch(denied,/Asli privat sintetis istimewa/);
 assert.match(await(await friend('/profile/'+memberId(15)+'?tab=reposts')).text(),/Asli privat sintetis istimewa/);
 assert.equal((await submit(a,'/app/post/'+id+'?/manage',{kind:'delete',confirm:'yes'})).status,303);
 const tomb=await(await friend('/app/post/'+repost)).text();assert.match(tomb,/Postingan asli tidak tersedia/);assert.doesNotMatch(tomb,/Asli privat sintetis istimewa/);
 assert.equal((await submit(friend,'/app/post/'+repost+'?/share',{operation:op(),kind:'repost',terms:'yes'})).status,404);
});

test('original photo in repost never bypasses viewer-specific block, scoped feed batches',async()=>{
 const a=client();await login(a,'friend@example.invalid');
 const b=client();await login(b,'second@example.invalid');
 const id=memberId(100),r=await submit(a,'/app/post/'+id+'?/share',{operation:op(),kind:'repost',terms:'yes'});
 assert.equal(r.status,303);const linked=r.headers.get('location');
 const own=await(await a(linked)).text(),media='/media/photo/'+id;
 assert.match(own,new RegExp(media));assert.equal((await a(media)).status,200);
 const visible=await b(linked);assert.equal(visible.status,200);const html=await visible.text();
 assert.match(html,/Postingan asli tidak tersedia/);assert.doesNotMatch(html,new RegExp(media));assert.equal((await b(media)).status,404);
 const before=fixture.counts['/rest/v1/rpc/fam_poll_results']||0;
 const feed=await a('/feed');assert.equal(feed.status,200);
 // A single batch only when a visible poll is present on the bounded page.
 assert.ok((fixture.counts['/rest/v1/rpc/fam_poll_results']||0)-before<=1);
});

test('feed reactions use same bounded page metrics and desired-state writes',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const id=memberId(100),fields={postId:id,kind:'like',desired:'yes'};
 assert.equal((await submit(a,'/feed?/react',fields)).status,303);
 assert.equal((await submit(a,'/feed?/react',fields)).status,303);
 const metric=(await fixture.stage.asUser(memberId(11),'select * from public.fam_post_metrics($1::uuid[])',[[id]]))[0];assert.equal(metric.liked,true);
 assert.equal((await submit(a,'/feed?/react',{...fields,kind:'bookmark'})).status,303);
 assert.equal((await submit(a,'/feed?/react',{...fields,kind:'bookmark'})).status,303);
 const saved=await(await a('/saved')).text();assert.match(saved,/Data khusus pengujian Amin/);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await submit(blocked,'/feed?/react',fields)).status,404);
 assert.equal((await submit(a,'/feed?/react',fields,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(a,'/feed?/react',{...fields,desired:'no'})).status,303);
 assert.equal((await fixture.stage.asUser(memberId(11),'select * from public.fam_post_metrics($1::uuid[])',[[id]]))[0].liked,false);
});

test('Konsul normalizes kabupaten but keeps Kota distinct, every bounded query obeys actual RLS',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const response=await a('/konsul');assert.equal(response.status,200);privateHeaders(response);
 const html=await response.text();assert.match(html,/Konsul Anda/);assert.match(html,/Kota Jepara/);assert.match(html,/Banyumas/);assert.doesNotMatch(html,/Kabupaten Jepara|Kab\. Banyumas|example\.invalid/);
 const groups=await fixture.stage.asUser(memberId(11),'select * from public.fam_web_konsul_groups($1,$2,0)',[sid,'']);assert.equal(groups[0].city_key,'jepara');assert.equal(groups[0].own,true);
 const members=await fixture.stage.asUser(memberId(11),'select * from public.fam_web_konsul_members($1,$2,0)',[sid,'jepara']);
 assert.ok(members.some(m=>m.user_id===memberId(1002)));assert.ok(!members.some(m=>[memberId(12),memberId(13),memberId(14),memberId(1004)].includes(m.user_id)));
 assert.equal(Number(groups.find(g=>g.city_key==='jepara').total),members.length);
 assert.match(await(await a('/konsul?city=jepara&tab=members')).text(),/Amin/);
 const city=await(await a('/konsul?city=jepara&tab=members')).text();assert.doesNotMatch(city,/Salim \(uji\)|Hasan \(uji\)|Fulan \(uji\)/);
 const discussion=await a('/konsul?city=jepara&tab=discussion');assert.equal(discussion.status,200);assert.doesNotMatch(await discussion.text(),/Data khusus pengujian Salim/);
 assert.equal((await a('/konsul?city=jepara&tab=agenda')).status,200);
 assert.equal((await a('/konsul?city=jepara&tab=umkm')).status,200);
 assert.equal((await a('/konsul?page=99999')).status,400);
 for(const email of ['pending@example.invalid','outside@example.invalid']){const c=client();await login(c,email);assert.equal((await c('/konsul')).status,403);}
 await assert.rejects(fixture.stage.asUser(memberId(11),'select * from public.fam_web_konsul_groups($1,$2,0)',['10000000-0000-0000-0000-000000000002','']),/Forbidden/);
});
test('UMKM private contact consent, native format, owner CAS edit/status and blocked photo',async()=>{
 const {readFile}=await import('node:fs/promises'),{createHash}=await import('node:crypto');
 const a=client();await login(a,'approved@example.invalid');
 const friend=client();await login(friend,'friend@example.invalid');
 const blocked=client();await login(blocked,'second@example.invalid');
 const operation=op(),fields={operation,name:'Produk uji sintetis',price:'Rp50.000',category:'Kuliner',status:'Tersedia',description:'Deskripsi dagangan uji',number:'+1 202 555 0123',contactConsent:'yes',terms:'yes'};
 for(const invalid of [{...fields,contactConsent:''},{...fields,category:'Tidak valid'},{...fields,number:'https://evil.invalid'},{...fields,audience:'public'}])assert.equal((await submit(a,'/umkm?/create',invalid)).status,400);
 const bytes=await readFile(new URL('./media/landscape.webp',import.meta.url));
 const form=new FormData();for(const [k,v] of Object.entries(fields))form.set(k,v);form.set('photo',new Blob([bytes],{type:'image/webp'}),'foto.webp');
 assert.equal((await a('/umkm?/create',{method:'POST',headers:{origin},body:form})).status,303);
 assert.equal((await submit(a,'/umkm?/create',fields)).status,303);
 const rows=await fixture.stage.asUser(memberId(11),'select id,body,is_public,photo_attached from public.posts where web_submission_id=$1',[operation]);assert.equal(rows.length,1);const id=rows[0].id;
 assert.match(rows[0].body,/^\[UMKM FAM\]\nProduk uji sintetis\nHarga: Rp50.000\nKategori: Kuliner\nStatus: Tersedia\n/);assert.match(rows[0].body,/WhatsApp: https:\/\/wa.me\/12025550123$/);assert.equal(rows[0].is_public,false);assert.equal(rows[0].photo_attached,true);
 const page=await friend('/umkm?category=Kuliner');assert.equal(page.status,200);privateHeaders(page);const html=await page.text();assert.match(html,/Produk uji sintetis/);assert.match(html,/https:\/\/wa.me\/12025550123/);assert.match(html,new RegExp('/media/photo/'+id));assert.doesNotMatch(html,/Kelola promosi/);
 assert.doesNotMatch(await(await friend('/umkm?category=Busana')).text(),/Produk uji sintetis/);
 assert.doesNotMatch(await(await blocked('/umkm')).text(),/Produk uji sintetis|12025550123/);
 assert.equal((await blocked('/media/photo/'+id)).status,404);
 const version=createHash('sha256').update(rows[0].body).digest('hex');
 const denied=await fixture.stage.asUser(memberId(15),'select public.fam_web_update_promotion($1,$2,$3,$4) as value',['7612b62c-9db4-46a8-8fb2-77be080e25d1',id,version,rows[0].body.replace('Status: Tersedia','Status: Habis')]);assert.equal(denied[0].value,false);
 await fixture.stage.setQuotaMode(3);try{assert.equal((await submit(a,'/umkm?/create',{...fields,operation:op()})).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 const update={id,version,kind:'status',status:'Habis',confirm:'yes',terms:'yes'};
 assert.equal((await submit(friend,'/umkm?/update',update)).status,403);
 assert.equal((await submit(a,'/umkm?/update',update,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(a,'/umkm?/update',{...update,confirm:''})).status,400);
 assert.equal((await submit(a,'/umkm?/update',update)).status,303);
 assert.equal((await submit(a,'/umkm?/update',{...update,status:'Tersedia'})).status,409);
 const current=(await fixture.stage.asUser(memberId(11),'select body from public.posts where id=$1',[id]))[0].body;
 assert.match(current,/Status: Habis/);
 const newVersion=createHash('sha256').update(current).digest('hex');
 assert.equal((await submit(a,'/umkm?/update',{...fields,id,version:newVersion,kind:'edit',price:'Rp75.000',status:'Tersedia'})).status,303);
 assert.match(await(await friend('/umkm')).text(),/Rp75.000/);
 assert.equal((await fixture.stage.asUser(memberId(15),'select * from public.fam_public_story($1,null)',[id])).length,0);
 assert.match(await(await friend('/konsul?city=jepara&tab=umkm')).text(),/Produk uji sintetis/);
 assert.equal((await submit(a,'/app/post/'+id+'?/manage',{kind:'visibility',audience:'public',publicConsent:'yes'})).status,403);
 for(const email of ['pending@example.invalid','outside@example.invalid']){const c=client();await login(c,email);assert.equal((await c('/umkm')).status,403);}
});

test('signup requires email confirmation, link scanner GET cannot consume it, signed-in user cannot be switched',async()=>{
 const c=client(), email='new-alumnus@example.invalid';
 const send=()=>submit(c,'/',{email,password:'synthetic-only',operation:'signup',role:'super_admin',redirect:'https://bad.example.invalid'});
 let r=await send();assert.equal(r.status,200);assert.match(await r.text(),/hanya simulasi/);
 assert.equal((await login(c,email)).status,401);
 let code=fixture.confirmation(email);assert.ok(code);
 const before=fixture.counts['/auth/v1/verify']||0;
 r=await c('/auth/confirm');assert.equal(r.status,200);assert.equal(fixture.counts['/auth/v1/verify']||0,before);assert.doesNotMatch(await r.text(),new RegExp(code));
 const other=client();await login(other,'approved@example.invalid');
 assert.equal((await submit(other,'/auth/confirm',{type:'signup',token:code})).status,409);
 assert.equal((await submit(c,'/auth/confirm',{type:'signup',token:code},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(c,'/auth/confirm',{type:'signup',token:'A'.repeat(43)})).status,400);
 r=await submit(c,'/',{email,operation:'resend'});assert.equal(r.status,200);
 const old=code;code=fixture.confirmation(email);assert.notEqual(old,code);
 assert.equal((await submit(c,'/auth/confirm',{type:'signup',token:old})).status,400);
 r=await submit(c,'/auth/confirm',{type:'signup',token:code});assert.equal(r.status,303);assert.equal(r.headers.get('location'),'/feed');assert.match(r.headers.getSetCookie().join(';'),/HttpOnly/);
 assert.equal((await submit(client(),'/auth/confirm',{type:'signup',token:code})).status,400);
 let html=await (await c('/feed')).text();assert.match(html,/Ajukan keanggotaan/);assert.doesNotMatch(html,/Data khusus pengujian|access_token|refresh_token/);
 assert.equal((await submit(c,'/feed?/apply',{name:'Calon Uji',year:'2020',cohort:'12',city:'Jepara',profession:'Pendidik',status:'approved',user_id:'forged',role:'super_admin'})).status,303);
 html=await (await c('/feed')).text();assert.match(html,/belum terverifikasi/);assert.doesNotMatch(html,/Ajukan keanggotaan|Data khusus pengujian/);
 assert.equal((await submit(c,'/feed?/apply',{name:'Calon Uji'})).status,409);
 assert.equal((await c('/admin')).status,403);
});
test('existing verified import claim runs without supplied identity or role, unconfirmed and non-imported users never auto-approved',async()=>{
 const email='imported-synthetic@example.invalid',c=client();
 await fixture.stage.seedImport(email,990001);
 assert.equal((await submit(c,'/',{email,password:'synthetic-only',operation:'signup'})).status,200);
 assert.equal((await login(c,email)).status,401);
 assert.equal((await c('/feed')).status,303);
 const code=fixture.confirmation(email);assert.ok(code);
 assert.equal((await submit(c,'/auth/confirm',{type:'signup',token:code,role:'super_admin',user_id:'forged'})).status,303);
 const html=await (await c('/feed')).text();assert.match(html,/Selamat datang, Import sintetis/);assert.match(html,/Data khusus pengujian/);
 assert.equal((await c('/admin')).status,403);
 fixture.revoke(email);assert.equal((await c('/feed')).status,303);
});
test('signup and email request are synthetic-only, no enumeration or supplied redirect',async()=>{
 const c=client(),before=fixture.counts['/auth/v1/signup']||0;
 assert.equal((await submit(c,'/',{email:'real@other.invalid',password:'synthetic-only',operation:'signup'})).status,400);
 assert.equal(fixture.counts['/auth/v1/signup']||0,before);
 const a=await submit(c,'/',{email:'approved@example.invalid',operation:'recover'}),b=await submit(c,'/',{email:'not-registered@example.invalid',operation:'recover'});
 assert.equal(a.status,200);assert.equal(b.status,200);
 assert.match(await a.text(),/Jika email dapat digunakan/);assert.match(await b.text(),/Jika email dapat digunakan/);
});

test('recovery changes only verified synthetic account, no normal session and local-only signout',async()=>{
 const email='recover-synthetic@example.invalid',registration=client(),anonymous=client();
 assert.equal((await submit(registration,'/',{email,password:'synthetic-only',operation:'signup'})).status,200);
 assert.equal((await submit(registration,'/auth/confirm',{type:'signup',token:fixture.confirmation(email)})).status,303);
 const count=fixture.activeSessions(email);assert.equal(count,1);
 assert.equal((await submit(anonymous,'/',{email,operation:'recover'})).status,200);
 const code=fixture.confirmation(email);assert.ok(code);
 const verifyCalls=fixture.counts['/auth/v1/verify']||0;
 assert.equal((await submit(anonymous,'/auth/confirm',{type:'recovery',token:code,password:'short',confirmation:'short'})).status,400);
 assert.equal((await submit(anonymous,'/auth/confirm',{type:'recovery',token:code,password:'new-password-uji',confirmation:'different-password'})).status,400);
 assert.equal((await submit(registration,'/auth/confirm',{type:'recovery',token:code,password:'new-password-uji',confirmation:'new-password-uji'})).status,409);
 assert.equal((await submit(anonymous,'/auth/confirm',{type:'recovery',token:code,password:'new-password-uji',confirmation:'new-password-uji'},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal(fixture.counts['/auth/v1/verify']||0,verifyCalls);
 const r=await submit(anonymous,'/auth/confirm',{type:'recovery',token:code,password:'new-password-uji',confirmation:'new-password-uji',user_id:'forged',redirect:'https://bad.example.invalid'});
 assert.equal(r.status,303);assert.equal(r.headers.get('location'),'/auth/done');assert.doesNotMatch(r.headers.getSetCookie().join(';'),/fam-preview-auth=base64/);
 assert.equal(fixture.activeSessions(email),count);
 assert.equal((await anonymous('/feed')).status,303);assert.equal((await anonymous('/admin')).status,303);
 assert.equal((await login(anonymous,email)).status,401);
 assert.equal((await login(anonymous,email,{fields:{password:'new-password-uji'}})).status,303);
 assert.equal((await submit(client(),'/auth/confirm',{type:'recovery',token:code,password:'other-password',confirmation:'other-password'})).status,400);
});
test('invite has no automatic session and expired or type-confused token never updates password',async()=>{
 const email='invite-synthetic@example.invalid',c=client();
 await fixture.stage.seedImport(email,990002);
 const code=await fixture.invite(email);assert.ok(code);
 const before=fixture.counts['/auth/v1/user']||0;
 assert.equal((await submit(c,'/auth/confirm',{type:'recovery',token:code,password:'new-password-uji',confirmation:'new-password-uji'})).status,400);
 assert.equal(fixture.counts['/auth/v1/user']||0,before);
 assert.equal((await submit(c,'/auth/confirm',{type:'invite',token:code,password:'new-password-uji',confirmation:'new-password-uji'})).status,303);
 assert.equal(fixture.activeSessions(email),0);assert.equal((await c('/feed')).status,303);
 assert.equal((await login(c,email,{fields:{password:'new-password-uji'}})).status,303);
 assert.match(await (await c('/feed')).text(),/Selamat datang, Import sintetis/);
 const expired='expired-invite@example.invalid',expiredCode=await fixture.invite(expired);fixture.expireConfirmation(expired);
 const r=await submit(client(),'/auth/confirm',{type:'invite',token:expiredCode,password:'new-password-uji',confirmation:'new-password-uji'});
 assert.equal(r.status,400);assert.equal(fixture.activeSessions(expired),0);
 assert.equal((await login(client(),expired,{fields:{password:'new-password-uji'}})).status,401);
});

test('password-update failure never leaves a logged-in recovery session or password echoed',async()=>{
 const c=client(),email='failed-invite@example.invalid',code=await fixture.invite(email);
 fixture.failPassword(email);
 const r=await submit(c,'/auth/confirm',{type:'invite',token:code,password:'synthetic-password-error',confirmation:'synthetic-password-error'});
 assert.equal(r.status,400);const html=await r.text();assert.match(html,/Kata sandi belum berhasil disimpan/);assert.doesNotMatch(html,/synthetic-password-error|access_token|refresh_token/);
 assert.equal(fixture.activeSessions(email),0);assert.equal((await c('/feed')).status,303);
 assert.equal((await login(c,email,{fields:{password:'synthetic-password-error'}})).status,401);
});

test('PKCE returns only to the originating flow, explicit confirmation, multiple slots remain independent',async()=>{
 const c=client(),wrong=client(),a='pkce-alpha@example.invalid',b='pkce-beta@example.invalid';
 assert.equal((await submit(c,'/',{email:a,password:'synthetic-only',operation:'signup'})).status,200);
 assert.equal((await submit(c,'/',{email:b,password:'synthetic-only',operation:'signup'})).status,200);
 const p1=fixture.pkce(a),p2=fixture.pkce(b);assert.ok(p1&&p2);assert.notEqual(p1.flowId,p2.flowId);
 const calls=fixture.counts['/auth/v1/token']||0;
 const r=await c('/auth/confirm?purpose=signup&sb_flow_id='+p1.flowId+'&code='+p1.code);
 assert.equal(r.status,200);assert.doesNotMatch(await r.text(),new RegExp(p1.code));assert.equal(fixture.counts['/auth/v1/token']||0,calls);
 assert.equal((await submit(wrong,'/auth/confirm',{type:'pkce-signup',token:p1.code,flowId:p1.flowId})).status,400);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-signup',token:p1.code,flowId:p1.flowId},{origin:'https://bad.example.invalid'})).status,403);
 const x=await submit(c,'/auth/confirm',{type:'pkce-signup',token:p1.code,flowId:p1.flowId});
 assert.equal(x.status,303);assert.equal(x.headers.get('location'),'/auth/confirmed');assert.equal(fixture.activeSessions(a),0);assert.equal((await c('/feed')).status,303);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-signup',token:p1.code,flowId:p1.flowId})).status,400);
 const y=await submit(c,'/auth/confirm',{type:'pkce-signup',token:p2.code,flowId:p2.flowId});
 assert.equal(y.status,303);assert.equal(fixture.activeSessions(b),0);
 assert.equal((await login(c,b)).status,303);
});
test('PKCE recovery demands correct verifier and original intent, never creates a normal session',async()=>{
 const a='pkce-recovery@example.invalid',setup=client(),c=client();
 assert.equal((await submit(setup,'/',{email:a,password:'synthetic-only',operation:'signup'})).status,200);
 assert.equal((await submit(setup,'/auth/confirm',{type:'signup',token:fixture.confirmation(a)})).status,303);
 assert.equal((await submit(c,'/',{email:a,operation:'recover'})).status,200);
 const proof=fixture.pkce(a);assert.ok(proof);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-recovery',token:proof.code,flowId:proof.flowId,password:'short',confirmation:'short'})).status,400);
 assert.equal((await submit(setup,'/auth/confirm',{type:'pkce-recovery',token:proof.code,flowId:proof.flowId,password:'new-synthetic-password',confirmation:'new-synthetic-password'})).status,409);
 const wrong=client();assert.equal((await submit(wrong,'/',{email:a,operation:'recover'})).status,200);const newer=fixture.pkce(a);assert.ok(newer);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-recovery',token:newer.code,flowId:proof.flowId,password:'new-synthetic-password',confirmation:'new-synthetic-password'})).status,400);
 const r=await submit(wrong,'/auth/confirm',{type:'pkce-recovery',token:newer.code,flowId:newer.flowId,password:'new-synthetic-password',confirmation:'new-synthetic-password'});
 assert.equal(r.status,303);assert.equal(r.headers.get('location'),'/auth/done');assert.equal(fixture.activeSessions(a),1);
 assert.equal((await wrong('/feed')).status,303);assert.equal((await login(wrong,a)).status,401);
 assert.equal((await login(wrong,a,{fields:{password:'new-synthetic-password'}})).status,303);
});
test('PKCE type confusion and expired code fail closed with no ordinary auth cookie',async()=>{
 const email='pkce-expired@example.invalid',c=client();
 assert.equal((await submit(c,'/',{email,password:'synthetic-only',operation:'signup'})).status,200);
 const proof=fixture.pkce(email);assert.ok(proof);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-recovery',token:proof.code,flowId:proof.flowId,password:'new-synthetic-password',confirmation:'new-synthetic-password'})).status,400);
 assert.equal(fixture.activeSessions(email),0);assert.equal((await c('/feed')).status,303);
 const expired='pkce-expired2@example.invalid';
 assert.equal((await submit(c,'/',{email:expired,password:'synthetic-only',operation:'signup'})).status,200);
 const p=fixture.pkce(expired);assert.ok(p);fixture.expireConfirmation(expired);
 assert.equal((await submit(c,'/auth/confirm',{type:'pkce-signup',token:p.code,flowId:p.flowId})).status,400);
 assert.equal(fixture.activeSessions(expired),0);assert.equal((await c('/feed')).status,303);
});

test('member routes never consume public aliases; direct hard reload and legacy root links obey RLS',async()=>{
 const id=uuidPost(100),old='/post/'+id,detail='/app/post/'+id;
 const guest=client(),approved=client(),blocked=client(),pending=client();
 await login(approved,'approved@example.invalid');await login(blocked,'second@example.invalid');await login(pending,'pending@example.invalid');
 for(const c of [guest,approved,blocked,pending]){
  for(const path of [old,'/post/alumni/'+id,'/alumni_test/status/1000000000']){
   const r=await c(path);assert.equal(r.status,404);privateHeaders(r);assert.doesNotMatch(await r.text(),/Data khusus pengujian Amin/);
  }
 }
 const a=await approved(detail);assert.equal(a.status,200);privateHeaders(a);assert.match(await a.text(),/Data khusus pengujian Amin/);
 const g=await guest(detail);assert.equal(g.status,303);assert.equal(g.headers.get('location'),'/?post='+id);
 assert.equal((await blocked(detail)).status,404);assert.equal((await pending(detail)).status,404);
 assert.equal((await approved(path(100))).status,200);
 const p=(await fixture.stage.asUser(memberId(11),'select status_id::text as status from public.posts where id=$1',[id]))[0].status;
 for(const suffix of ['?post='+id,'?status='+p]){
  assert.equal((await approved('/'+suffix)).headers.get('location'),detail);
  assert.equal((await blocked('/'+suffix)).headers.get('location'),'/feed');
  assert.equal((await pending('/'+suffix)).headers.get('location'),'/feed');
 }
 const loginLink=client(),r=await submit(loginLink,'/?post='+id,{email:'friend@example.invalid',password:'synthetic-only'});
 assert.equal(r.status,303);assert.equal(r.headers.get('location'),detail);
 for(const suffix of ['?post=bad','?post='+id+'&post='+id,'?post='+id+'&status=1000000000','?status=9999999999999999999','?post=https%3A%2F%2Fbad.example.invalid']){
  assert.equal((await approved('/'+suffix)).headers.get('location'),'/feed');
 }
});

test('notifications use actual reply/mention triggers, recipient-only, bounded unread and explicit read',async()=>{
 const owner=client(),friend=client(),blocked=client(),pending=client(),outside=client();
 await login(owner,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(blocked,'second@example.invalid');await login(pending,'pending@example.invalid');await login(outside,'outside@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',operation=op();
 assert.equal((await publish(owner,{body:'Postingan notifikasi sintetis',operation,terms:'yes'})).status,303);
 const id=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[operation]))[0].id;
 const handle=(await fixture.stage.asUser(memberId(11),'select mention_handle from public.memberships where school_id=$1 and user_id=$2',[sid,memberId(11)]))[0].mention_handle;
 const message='Notifikasi spesifik sintetis @'+handle,reply=op();
 assert.equal((await comment(friend,id,{body:message,operation:reply,terms:'yes'})).status,303);
 const get=async(who)=>(await fixture.stage.asUser(memberId(who),'select public.fam_web_notifications($1,0,false) value',[sid]))[0].value;
 const mentionOp=op();assert.equal((await publish(friend,{body:'Sapaan berbeda sintetis @'+handle,operation:mentionOp,terms:'yes'})).status,303);
 const mentionPost=(await fixture.stage.asUser(memberId(15),'select id from public.posts where web_submission_id=$1',[mentionOp]))[0].id;
 const data=await get(11),r=data.rows.find(n=>n.kind==='reply'&&n.post_id===id),m=data.rows.find(n=>n.kind==='mention'&&n.post_id===mentionPost);
 assert.ok(r&&m);assert.equal(data.rows.some(n=>n.kind==='mention'&&n.post_id===id),false,'reply+mention deduplicated by existing trigger');assert.equal(r.read_at,null);assert.equal(m.read_at,null);
 const html=await(await owner('/notifications')).text();assert.match(html,/Notifikasi spesifik sintetis/);assert.match(html,/menyebut Anda/);assert.match(html,/Belum dibaca/);assert.doesNotMatch(html,/recipient_id|actor_id|applicant_id|access_token/);
 assert.equal((await get(11)).rows.find(n=>n.id===r.id).read_at,null);
 assert.equal((await pending('/notifications')).status,403);assert.equal((await outside('/notifications')).status,403);assert.equal((await client()('/notifications')).status,303);
 assert.doesNotMatch(await(await blocked('/notifications')).text(),/Notifikasi spesifik sintetis/);
 assert.equal((await submit(blocked,'/notifications?/open',{kind:'reply',id:r.id,recipient_id:memberId(11)})).status,404);
 assert.equal((await submit(friend,'/notifications?/open',{kind:'mention',id:m.id})).status,404);
 assert.equal((await submit(owner,'/notifications?/open',{kind:'reply',id:r.id},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await get(11)).rows.find(n=>n.id===r.id).read_at,null);
 const read=await submit(owner,'/notifications?/open',{kind:'reply',id:r.id,post_id:'forged'});assert.equal(read.status,303);assert.equal(read.headers.get('location'),'/app/post/'+id+'#comment-'+r.comment_id);
 assert.ok((await get(11)).rows.find(n=>n.id===r.id).read_at);
 assert.equal((await submit(owner,'/notifications?/open',{kind:'mention',id:m.id})).status,303);
 assert.ok((await get(11)).rows.find(n=>n.id===m.id).read_at);
 assert.match(await(await owner('/feed')).text(),/Notifikasi/);
 await assert.rejects(fixture.stage.asUser(memberId(13),'select public.fam_web_notifications($1,0,false)',[sid]),/Not available/);
 // An already-existing reply is now hidden by a newly asserted block.
 await fixture.stage.asUser(memberId(11),"insert into public.member_preferences(school_id,target_id,kind) values($1,$2,'block')",[sid,memberId(15)]);
 try{assert.doesNotMatch(await(await owner('/notifications')).text(),/Notifikasi spesifik sintetis/);assert.equal((await submit(owner,'/notifications?/open',{kind:'reply',id:r.id})).status,404);}
 finally{await fixture.stage.asUser(memberId(11),"delete from public.member_preferences where school_id=$1 and user_id=$2 and target_id=$3 and kind='block'",[sid,memberId(11),memberId(15)]);}
 fixture.revoke('friend@example.invalid');assert.equal((await friend('/notifications')).status,303);
});
test('registration alerts are generic, scoped to owner and live administrator role',async()=>{
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',superAdmin=client(),admin=client(),mod=client();
 await login(superAdmin,'directory0@example.invalid');await login(admin,'directory1@example.invalid');await login(mod,'directory2@example.invalid');
 const get=async(id)=>(await fixture.stage.asUser(memberId(id),'select public.fam_web_notifications($1,0,false) value',[sid]))[0].value;
 const alerts=(await get(1001)).rows.filter(n=>n.kind==='registration');assert.ok(alerts.length);
 const own=alerts[0];assert.doesNotMatch(await(await admin('/notifications')).text(),/applicant_id|applicant@example.invalid/);
 assert.doesNotMatch(await(await mod('/notifications')).text(),/Pendaftaran anggota baru|Alumni baru bergabung/);
 assert.equal((await submit(superAdmin,'/notifications?/open',{kind:'registration',id:own.id})).status,404);
 const q=await submit(admin,'/notifications?/open',{kind:'registration',id:own.id});assert.equal(q.status,303);assert.equal(q.headers.get('location'),'/admin?view=pending');
 assert.equal((await submit(superAdmin,'/admin?/act',{kind:'roles',id:memberId(1001),decision:'member',reason:'Uji pencabutan hak notifikasi',confirm:'yes'})).status,303);
 try{assert.equal((await get(1001)).rows.filter(n=>n.kind==='registration').length,0);assert.equal((await submit(admin,'/notifications?/open',{kind:'registration',id:own.id})).status,404);}
 finally{assert.equal((await submit(superAdmin,'/admin?/act',{kind:'roles',id:memberId(1001),decision:'admin',reason:'Pulihkan hak sintetis uji',confirm:'yes'})).status,303);}
});

test('mention search is explicit, minimal projected, recipient scoped and capped',async()=>{
 const owner=client(),friend=client(),pending=client(),outside=client();
 await login(owner,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(pending,'pending@example.invalid');await login(outside,'outside@example.invalid');
 const before=fixture.counts['/rest/v1/rpc/fam_web_mention_search']||0;
 assert.equal((await client()('/api/mentions?q=alumni')).status,401);
 assert.equal((await pending('/api/mentions?q=alumni')).status,403);
 assert.equal((await outside('/api/mentions?q=alumni')).status,403);
 for(const q of ['x','%25','abc&q=other','abc%2Cfoo','%00'])assert.equal((await owner('/api/mentions?q='+q)).status,400);
 assert.equal(fixture.counts['/rest/v1/rpc/fam_web_mention_search']||0,before);
 const r=await owner('/api/mentions?q=Alumni');assert.equal(r.status,200);assert.match(r.headers.get('cache-control'),/private, no-store/);const result=await r.json();
 assert.equal(result.rows.length,20);assert.ok(result.rows.every(row=>Object.keys(row).sort().join(',')==='handle,name'));
 const denied=await(await owner('/api/mentions?q=Salim')).json();assert.equal(denied.rows.length,0);
 const visible=await(await friend('/api/mentions?q=Salim')).json();assert.ok(visible.rows.some(n=>n.name.includes('Salim')));
 const own=await(await owner('/api/mentions?q=amin_baru')).json();assert.equal(own.rows.length,0);
 const other=await(await friend('/api/mentions?q=%40amin_baru')).json();assert.ok(other.rows.some(n=>n.handle==='amin_baru'));
 await fixture.stage.setQuotaMode(3);
 try{assert.equal((await owner('/api/mentions?q=Alumni')).status,429);}finally{await fixture.stage.setQuotaMode(0);}
 fixture.revoke('friend@example.invalid');assert.equal((await friend('/api/mentions?q=Alumni')).status,401);
});

test('link card requires current member and public RLS, actual Worker checks public view before cached metadata',async()=>{
 const a=client(),friend=client(),blocked=client(),pending=client();
 await login(a,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(blocked,'second@example.invalid');await login(pending,'pending@example.invalid');
 const body='Radio sintetis https://radio-public.example.org/news',operation=op(),privateOp=op();
 assert.equal((await publish(a,{body,operation,audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 assert.equal((await publish(a,{body,operation:privateOp,terms:'yes'})).status,303);
 const getId=async op=>(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[op]))[0].id;
 const id=await getId(operation),privateId=await getId(privateOp),endpoint='/api/link-preview/'+id;
 const worker=()=>fixture.counts['link.worker']||0,external=()=>fixture.counts['link.external']||0,rpc=()=>fixture.counts['link.public_rpc']||0;
 const before=worker();
 assert.equal((await client()(endpoint)).status,401);assert.equal((await blocked(endpoint)).status,404);assert.equal((await pending(endpoint)).status,403);
 assert.equal((await a('/api/link-preview/'+privateId)).status,404);assert.equal((await a(endpoint+'?url=https://bad.example.invalid')).status,404);
 assert.equal(worker(),before);
 const html=await(await a('/feed')).text();assert.match(html,/Tampilkan pratinjau tautan/);assert.equal(worker(),before);
 const n=external(),p=rpc();
 const cold=await friend(endpoint);assert.equal(cold.status,200);assert.match(cold.headers.get('cache-control'),/private, no-store/);const card=await cold.json();
 assert.equal(card.title,'Radio & kajian sintetis');assert.equal(card.url,'https://radio-public.example.org/news');assert.match(card.image,/^data:image\/png;base64,/);
 assert.equal(external(),n+2);assert.equal(rpc(),p+1);
 assert.equal((await friend(endpoint)).status,200);assert.equal(external(),n+2);assert.equal(rpc(),p+2);
 fixture.setLinkMode('oversize');try{assert.equal((await friend(endpoint)).status,404);}finally{fixture.setLinkMode('normal');}
 fixture.setLinkMode('wrong-target');try{assert.equal((await friend(endpoint)).status,404);}finally{fixture.setLinkMode('normal');}
 fixture.setLinkMode('bad-image');try{const r=await friend(endpoint);assert.equal(r.status,200);assert.equal((await r.json()).image,null);}finally{fixture.setLinkMode('normal');}
 await fixture.stage.setMediaMode(4);try{const c=worker();assert.equal((await friend(endpoint)).status,429);assert.equal(worker(),c);}finally{await fixture.stage.setMediaMode(0);}
 const manage='/app/post/'+id+'?/manage',old=worker();
 assert.equal((await submit(a,manage,{kind:'visibility',audience:'private'})).status,303);
 assert.equal((await friend(endpoint)).status,404);assert.equal(worker(),old);assert.equal(external(),n+2);
 // Actual old public Worker also denies after database revocation, independent of proxy.
 const direct=await fetch(fixture.url+'/link-preview/'+id);assert.equal(direct.status,404);assert.equal(external(),n+2);
 const bad=op();assert.equal((await publish(a,{body:'https://radio-public.example.org/reset?token=secret',operation:bad,audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 const badId=await getId(bad),after=worker();assert.equal((await a('/api/link-preview/'+badId)).status,404);assert.equal(worker(),after);
 const gone=op();assert.equal((await publish(a,{body,operation:gone,audience:'public',publicConsent:'yes',terms:'yes'})).status,303);const goneId=await getId(gone);
 assert.equal((await submit(a,'/app/post/'+goneId+'?/manage',{kind:'delete',confirm:'yes'})).status,303);
 assert.equal((await friend('/api/link-preview/'+goneId)).status,404);assert.equal(worker(),after);
 const mix=op();assert.equal((await publish(a,{body:'https://youtu.be/abcdefghijk '+body,operation:mix,audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 assert.equal((await a('/api/link-preview/'+await getId(mix))).status,404);assert.equal(worker(),after);
});

test('profile safety actions are explicit, idempotent and recipient/role scoped',async()=>{
 const a=client(),friend=client(),mod=client(),pending=client(),outside=client();
 await login(a,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(mod,'directory2@example.invalid');await login(pending,'pending@example.invalid');await login(outside,'outside@example.invalid');
 const me=memberId(11),peer=memberId(15),target=profilePath(15)+'?/safety',sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',reason='Laporan profil sintetis uji';
 assert.equal((await submit(a,target,{kind:'report',reason})).status,400);
 assert.equal((await submit(a,target,{kind:'report',reason:'pendek',confirm:'yes'})).status,400);
 assert.equal((await submit(a,profilePath(11)+'?/safety',{kind:'report',reason,confirm:'yes'})).status,400);
 assert.equal((await submit(a,profilePath(14)+'?/safety',{kind:'report',reason,confirm:'yes'})).status,404);
 assert.equal((await submit(pending,target,{kind:'report',reason,confirm:'yes'})).status,404);
 assert.equal((await submit(outside,target,{kind:'report',reason,confirm:'yes'})).status,404);
 assert.equal((await submit(a,target,{kind:'report',reason,confirm:'yes'},{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(a,target,{kind:'report',reason,confirm:'yes',reporter_id:memberId(12),target_id:me,role:'super_admin'})).status,200);
 assert.equal((await submit(a,target,{kind:'report',reason,confirm:'yes'})).status,200);
 const reports=await fixture.stage.asUser(memberId(1002),'select * from public.fam_pending_profile_reports($1)',[sid]);
 const own=reports.filter(r=>r.reason===reason);assert.equal(own.length,1);assert.equal(own[0].target_id,peer);
 assert.equal((await a('/admin?view=profiles')).status,403);
 assert.match(await(await mod('/admin?view=profiles')).text(),/Laporan profil sintetis uji/);
 await assert.rejects(fixture.stage.asUser(me,'select * from fam_private.profile_reports'),/permission denied/i);
 assert.equal((await submit(mod,'/admin?/act',{kind:'profiles',id:String(own[0].id),decision:'resolve',confirm:'yes'})).status,303);
 assert.doesNotMatch(await(await mod('/admin?view=profiles')).text(),/Laporan profil sintetis uji/);
});
test('mute hides content and notifications but preserves profile and own controls; block denies across surfaces',async()=>{
 const a=client(),friend=client(),pending=client(),outside=client();
 await login(a,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(pending,'pending@example.invalid');await login(outside,'outside@example.invalid');
 const peer=memberId(15),me=memberId(11),target=profilePath(15)+'?/safety',sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',operation=op();
 const handle=(await fixture.stage.asUser(me,'select mention_handle from public.memberships where school_id=$1 and user_id=$2',[sid,me]))[0].mention_handle;
 assert.equal((await publish(friend,{body:'Kontrol profil sintetis @'+handle+' https://radio-public.example.org/news',operation,audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 const id=(await fixture.stage.asUser(peer,'select id from public.posts where web_submission_id=$1',[operation]))[0].id;
 assert.equal((await a('/api/link-preview/'+id)).status,200);
 const hasNotice=async()=>((await fixture.stage.asUser(me,'select public.fam_web_notifications($1,0,false) value',[sid]))[0].value.rows).some(n=>n.kind==='mention'&&n.post_id===id);
 assert.equal(await hasNotice(),true);
 assert.equal((await submit(a,target,{kind:'mute'})).status,400);
 assert.equal((await submit(a,profilePath(11)+'?/safety',{kind:'mute',confirm:'yes'})).status,400);
 assert.equal((await submit(pending,target,{kind:'block',confirm:'yes'})).status,404);
 assert.equal((await submit(outside,target,{kind:'block',confirm:'yes'})).status,404);
 assert.equal((await submit(a,profilePath(14)+'?/safety',{kind:'block',confirm:'yes'})).status,404);
 for(let i=0;i<2;i++)assert.equal((await submit(a,target,{kind:'mute',confirm:'yes',target_id:me,user_id:peer})).status,200);
 assert.equal((await a(profilePath(15))).status,200);
 assert.doesNotMatch(await(await a(profilePath(15))).text(),/Kontrol profil sintetis/);
 assert.doesNotMatch(await(await a('/feed')).text(),/Kontrol profil sintetis/);
 assert.equal((await a('/app/post/'+id)).status,404);
 assert.equal((await a('/api/link-preview/'+id)).status,404);
 assert.match(await(await a('/inbox/preferences')).text(),/Dibisukan/);
 assert.equal(await hasNotice(),false);
 assert.equal((await a('/inbox/'+peer)).status,404);
 assert.match(await(await a(profilePath(15))).text(),/Alumni ini dibisukan/);
 assert.equal((await submit(a,'/inbox/preferences?/remove',{target:peer,kind:'mute',user_id:peer})).status,303);
 assert.equal((await a('/app/post/'+id)).status,200);assert.equal(await hasNotice(),true);
 for(let i=0;i<2;i++)assert.equal((await submit(a,target,{kind:'block',confirm:'yes'})).status,303);
 assert.equal((await a(profilePath(15))).status,404);assert.equal((await friend(profilePath(11))).status,404);
 assert.equal((await a(profilePhoto(15,'avatar'))).status,404);assert.equal((await a('/inbox/'+peer)).status,404);
 assert.equal((await a('/api/link-preview/'+id)).status,404);
 assert.equal((await(await a('/api/mentions?q=Ukasyah')).json()).rows.length,0);
 assert.doesNotMatch(await(await a('/feed')).text(),/Kontrol profil sintetis/);
 assert.match(await(await a('/inbox/preferences')).text(),/Ukasyah/);
 assert.equal((await a('/inbox/preferences?page=1000')).status,400);
 assert.equal((await submit(a,'/inbox/preferences?/remove',{target:peer,kind:'block'})).status,303);
 assert.equal((await a(profilePath(15))).status,200);assert.equal((await a('/api/link-preview/'+id)).status,200);
 await fixture.stage.setQuotaMode(4);
 try{assert.equal((await submit(a,target,{kind:'block',confirm:'yes'})).status,503);}finally{await fixture.stage.setQuotaMode(0);}
 fixture.revoke('friend@example.invalid');assert.equal((await submit(friend,profilePath(11)+'?/safety',{kind:'block',confirm:'yes'})).status,303);
});

test('feed author badge is verified, RLS-bounded and does not add an upstream request',async()=>{
 const a=client();await login(a,'approved@example.invalid');
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 const rows=await fixture.stage.asUser(memberId(11),'select * from public.fam_web_feed_authors($1::uuid,$2::uuid[])',[sid,[memberId(1000),memberId(11),memberId(12),memberId(14)]]);
 assert.equal(rows.find(x=>x.user_id===memberId(1000))?.management_role,'super_admin');
 assert.equal(rows.find(x=>x.user_id===memberId(11))?.management_role,null);
 assert.ok(rows.every(x=>![memberId(12),memberId(14)].includes(x.user_id)));
 assert.equal((await fixture.stage.asUser(memberId(13),'select * from public.fam_web_feed_authors($1::uuid,$2::uuid[])',[sid,[memberId(1000)]])).length,0);
 await assert.rejects(fixture.stage.asAnon('select * from public.fam_web_feed_authors($1::uuid,$2::uuid[])',[sid,[memberId(1000)]]));
 const before=fixture.counts['/rest/v1/rpc/fam_web_feed_authors']||0;
 await a('/feed');assert.equal(fixture.counts['/rest/v1/rpc/fam_web_feed_authors'],before+1);
});

test('post impressions: POST only, deduplicated daily, no own, blocked, muted, outside, pending or quota writes',async()=>{
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1',id=memberId(100),own=memberId(11),viewer=memberId(1000);
 const c=client();await login(c,'directory0@example.invalid');
 const post=(ids,headers={})=>c('/api/views',{method:'POST',headers:{origin,'content-type':'application/json',...headers},body:JSON.stringify({ids})});
 const old=Number((await fixture.stage.asUser(own,'select view_count from public.posts where id=$1',[id]))[0].view_count);
 assert.equal((await c('/api/views')).status,405);
 assert.equal((await post([id],{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await post(Array(21).fill(id))).status,400);
 assert.equal((await post(['invalid'])).status,400);
 for(let i=0;i<2;i++){const r=await post([id,id,memberId(400)]);assert.equal(r.status,200);assert.deepEqual((await r.json()).rows,[{id,views:old+1}]);}
 const a=client();await login(a,'approved@example.invalid');
 const aResponse=await a('/api/views',{method:'POST',headers:{origin,'content-type':'application/json'},body:JSON.stringify({ids:[id,memberId(200),memberId(400)]})});
 assert.equal(aResponse.status,200);assert.deepEqual((await aResponse.json()).rows,[]);
 const pending=client();await login(pending,'pending@example.invalid');
 assert.deepEqual((await(await pending('/api/views',{method:'POST',headers:{origin,'content-type':'application/json'},body:JSON.stringify({ids:[id]})})).json()).rows,[]);
 assert.equal((await submit(c,"/profile/"+own+"?/safety",{kind:"mute",confirm:"yes"})).status,200);
 try{assert.deepEqual((await(await post([memberId(101)])).json()).rows,[]);}finally{assert.equal((await submit(c,"/inbox/preferences?/remove",{target:own,kind:"mute"})).status,303);}
 await fixture.stage.setQuotaMode(2);try{const r=await post([memberId(101)]);assert.deepEqual((await r.json()).rows,[]);}finally{await fixture.stage.setQuotaMode(0);}
 await assert.rejects(fixture.stage.asAnon('select * from public.fam_web_record_views($1::uuid,$2::uuid[])',[sid,[id]]));
 assert.equal(Number((await fixture.stage.asUser(own,'select view_count from public.posts where id=$1',[id]))[0].view_count),old+1);
 fixture.revoke('directory0@example.invalid');assert.equal((await post([id])).status,401);
});

test('comment impressions use exact native daily count and current parent/author RLS',async()=>{
 const a=client(),friend=client(),blocked=client(),pending=client(),outside=client();
 await login(a,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(blocked,'second@example.invalid');await login(pending,'pending@example.invalid');await login(outside,'outside@example.invalid');
 const postId=memberId(100),cid=op(),f=await comment(friend,postId,{operation:cid,body:'Tayangan komentar sintetis',terms:'yes'});assert.equal(f.status,303);
 const view=(c,ids,headers={})=>c('/api/comment-views',{method:'POST',headers:{origin,'content-type':'application/json',...headers},body:JSON.stringify({ids})});
 const own=await view(friend,[cid]);assert.deepEqual((await own.json()).rows,[]);
 const old=Number((await fixture.stage.asUser(memberId(15),'select view_count from public.post_comments where id=$1',[cid]))[0].view_count);
 for(const c of [blocked,pending,outside])assert.deepEqual((await(await view(c,[cid])).json()).rows,[]);
 assert.equal((await view(a,[cid],{origin:'https://bad.invalid'})).status,403);
 assert.equal((await client()('/api/comment-views')).status,405);assert.equal((await view(client(),[cid])).status,401);
 assert.equal((await view(a,Array(21).fill(cid))).status,400);
 await fixture.stage.setQuotaMode(2);try{assert.deepEqual((await(await view(a,[cid])).json()).rows,[]);}finally{await fixture.stage.setQuotaMode(0);}
 for(let i=0;i<2;i++){const r=await view(a,[cid,cid]);assert.equal(r.status,200);assert.deepEqual((await r.json()).rows,[{id:cid,views:old+1}]);}
 assert.match(await(await a(postPath(postId))).text(),/Tayangan komentar sintetis/);
 assert.match(await(await a(profilePath(11)+'?discussion='+postId)).text(),/Tayangan komentar sintetis/);
 assert.equal((await submit(a,profilePath(15)+'?/safety',{kind:'mute',confirm:'yes'})).status,200);
 try{assert.deepEqual((await(await view(a,[cid])).json()).rows,[]);}finally{assert.equal((await submit(a,'/inbox/preferences?/remove',{target:memberId(15),kind:'mute'})).status,303);}
 fixture.revoke('approved@example.invalid');assert.equal((await view(a,[cid])).status,401);
 await assert.rejects(fixture.stage.asAnon('select * from public.fam_web_record_comment_views($1::uuid,$2::uuid[])',['7612b62c-9db4-46a8-8fb2-77be080e25d1',[cid]]));
});

test('saved timeline preserves own bookmark, reactions and poll vote scoped to member',async()=>{
 const a=client(),friend=client(),blocked=client();
 await login(a,'approved@example.invalid');await login(friend,'friend@example.invalid');await login(blocked,'second@example.invalid');
 const id=op(),fields={operation:id,body:'Polling tersimpan sintetis',audience:'private',terms:'yes',option1:'Jepara',option2:'Banyumas',pollHours:'24'};
 assert.equal((await submit(a,'/feed?/publish',fields)).status,303);
 const pid=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[id]))[0].id;
 for(const c of [a,friend])assert.equal((await submit(c,postPath(pid)+'?/reaction',{kind:'bookmark',desired:'yes'})).status,303);
 assert.match(await(await friend('/saved')).text(),/Polling tersimpan sintetis/);
 assert.equal((await submit(friend,'/saved?/vote',{postId:pid,choice:'2'})).status,303);
 assert.equal((await submit(friend,'/saved?/vote',{postId:pid,choice:'1'})).status,303);
 const result=await fixture.stage.asUser(memberId(15),'select * from public.fam_poll_results($1::uuid[])',[[pid]]);assert.equal(Number(result.find(x=>x.selected).choice),2);
 assert.equal((await submit(friend,'/saved?/react',{postId:pid,kind:'like',desired:'yes'})).status,303);
 assert.equal((await submit(blocked,'/saved?/react',{postId:pid,kind:'like',desired:'yes'})).status,404);
 assert.equal((await submit(friend,'/saved?/react',{postId:pid,kind:'bookmark',desired:'no'})).status,303);
 assert.doesNotMatch(await(await friend('/saved')).text(),/Polling tersimpan sintetis/);
 assert.match(await(await a('/saved')).text(),/Polling tersimpan sintetis/);
});

test('quota dashboard exposes measured aggregates only, admin read and super-admin override, maintenance readable',async()=>{
 const admin=client(),superadmin=client(),moderator=client(),member=client();
 await login(admin,'directory1@example.invalid');await login(superadmin,'directory0@example.invalid');await login(moderator,'directory2@example.invalid');await login(member,'approved@example.invalid');
 for(const c of [moderator,member])assert.equal((await c('/admin/quota')).status,403);
 const response=await admin('/admin/quota');assert.equal(response.status,200);privateHeaders(response);const html=await response.text();assert.match(html,/Database Supabase/);assert.doesNotMatch(html,/fam_r2_quota_secret|service_role|Atur pembatasan media sementara/);
 assert.equal((await submit(admin,'/admin/quota?/override',{mode:'2',reason:'Uji pembatasan sementara',confirm:'yes'})).status,403);
 assert.equal((await submit(superadmin,'/admin/quota?/override',{mode:'2',reason:'Uji pembatasan sementara'})).status,400);
 assert.equal((await submit(superadmin,'/admin/quota?/override',{mode:'1',reason:'Uji pembatasan sementara',confirm:'yes'})).status,400);
 assert.equal((await submit(superadmin,'/admin/quota?/override',{mode:'2',reason:'Uji pembatasan sementara',confirm:'yes'},{origin:'https://bad.invalid'})).status,403);
 assert.equal((await submit(superadmin,'/admin/quota?/override',{mode:'2',reason:'Uji pembatasan sementara',confirm:'yes'})).status,303);
 const sid='7612b62c-9db4-46a8-8fb2-77be080e25d1';
 try{
  const r=(await fixture.stage.asUser(memberId(1000),'select public.fam_quota_dashboard($1) as value',[sid]))[0].value;
  assert.equal(r.media_override.mode,2);assert.ok(Date.parse(r.media_override.expires_at)>Date.now());
  assert.match(await(await admin('/admin/quota')).text(),/Pembatasan media sementara sampai/);
  await fixture.stage.setQuotaMode(4);assert.equal((await superadmin('/admin/quota')).status,200);
 }finally{await fixture.stage.setQuotaMode(0);assert.equal((await submit(superadmin,'/admin/quota?/override',{mode:'0',reason:'Akhiri simulasi pembatasan',confirm:'yes'})).status,303);}
 await assert.rejects(fixture.stage.asUser(memberId(1001),'select public.fam_set_media_quota_override($1,2,$2)',[sid,'Uji tidak berhak']));
});

test('approved navigation exposes verified own admin center only, mobile profile shortcut is authenticated',async()=>{
 const admin=client(),member=client(),pending=client();await login(admin,'directory0@example.invalid');await login(member,'approved@example.invalid');await login(pending,'pending@example.invalid');
 assert.match(await(await admin('/feed')).text(),/Super Admin Center/);
 assert.doesNotMatch(await(await member('/feed')).text(),/Super Admin Center/);
 assert.doesNotMatch(await(await pending('/feed')).text(),/mobile-bottom-nav/);
 const r=await member('/profile/me');assert.equal(r.status,303);assert.equal(r.headers.get('location'),profilePath(11));
 assert.equal((await client()('/profile/me')).headers.get('location'),'/');
});

test('manual upstream redirect is denied without forwarding a private token or following location',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const opId=op();assert.equal((await submit(c,'/feed?/publish',{operation:opId,body:'https://radio-public.example.org/news',audience:'public',publicConsent:'yes',terms:'yes'})).status,303);
 const id=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[opId]))[0].id;
 const calls=fixture.counts['/redirect-target']||0;
 fixture.setProxyRedirect(true);
 try{
  for(const url of [path(100),profilePhoto(11,'avatar'),'/api/link-preview/'+id]){const r=await c(url);assert.ok(r.status>=400&&r.status<600);assert.doesNotMatch(await r.text(),/redirect-target/);}
  assert.equal(fixture.counts['/redirect-target']||0,calls);
 }finally{fixture.setProxyRedirect(false);}
 assert.equal((await c(path(100))).status,200);
});

test('eligible YouTube post renders a click-only player affordance; blocked and malformed links cannot embed',async()=>{
 const c=client();await login(c,'approved@example.invalid');
 const id='Abcdef123_-',operation=op();
 assert.equal((await submit(c,'/feed?/publish',{operation,body:'Video sintetis https://www.youtube.com/watch?v='+id+'&autoplay=1',audience:'private',terms:'yes'})).status,303);
 const post=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[operation]))[0].id;
 const r=await c('/app/post/'+post);const html=await r.text();
 assert.equal(r.status,200);assert.match(html,/Tampilkan video YouTube/);assert.doesNotMatch(html,/<iframe\b|Tampilkan pratinjau tautan/);
 assert.match(r.headers.get('content-security-policy')||'',/frame-src https:\/\/www\.youtube-nocookie\.com/);
 const blocked=client();await login(blocked,'second@example.invalid');assert.equal((await blocked('/app/post/'+post)).status,404);
 assert.equal((await client()('/app/post/'+post)).status,303);
 const bad=op();assert.equal((await submit(c,'/feed?/publish',{operation:bad,body:'Video palsu https://youtube.com.evil.invalid/watch?v='+id,audience:'private',terms:'yes'})).status,303);
 const row=(await fixture.stage.asUser(memberId(11),'select id from public.posts where web_submission_id=$1',[bad]))[0].id;
 assert.doesNotMatch(await(await c('/app/post/'+row)).text(),/Tampilkan video YouTube|<iframe\b/);
});

test('own password changes require current identity and password, use only isolated fresh session and never echo credentials',async()=>{
 const c=client();await login(c,'friend@example.invalid');
 const own='/profile/'+memberId(15)+'/password',other='/profile/'+memberId(11)+'/password';
 const pw='AnotherSyntheticPassword2027!',fields={current:'synthetic-only',password:pw,confirmation:pw};
 const ownScreen=await c(own);assert.equal(ownScreen.status,200);privateHeaders(ownScreen);
 assert.match(await ownScreen.text(),/Kata sandi saat ini/);
 assert.match(await(await c('/profile/'+memberId(15))).text(),/Ubah kata sandi/);
 assert.doesNotMatch(await(await c('/profile/'+memberId(11))).text(),/Ubah kata sandi/);
 const initial=fixture.counts['/auth/v1/user']||0;
 assert.equal((await c(other)).status,404);
 assert.equal((await submit(c,other,fields)).status,404);
 assert.equal((await submit(client(),own,fields)).status,303);
 const pending=client();await login(pending,'pending@example.invalid');
 assert.equal((await submit(pending,'/profile/'+memberId(13)+'/password',fields)).status,404);
 assert.equal((await submit(c,own,fields,{origin:'https://bad.example.invalid'})).status,403);
 assert.equal((await submit(c,own,{...fields,user_id:memberId(11)})).status,400);
 assert.equal((await submit(c,own,{...fields,confirmation:'different'})).status,400);
 const sessions=fixture.activeSessions('friend@example.invalid');
 let r=await submit(c,own,{...fields,current:'WrongSyntheticPass'});
 assert.equal(r.status,400);assert.doesNotMatch(await r.text(),/WrongSyntheticPass|AnotherSyntheticPassword2027/);
 assert.equal(fixture.activeSessions('friend@example.invalid'),sessions);
 r=await submit(c,own,fields);assert.equal(r.status,200);privateHeaders(r);
 const html=await r.text();assert.match(html,/Kata sandi berhasil diubah/);assert.doesNotMatch(html,/AnotherSyntheticPassword2027|synthetic-only|access_token|refresh_token/);
 assert.equal(fixture.activeSessions('friend@example.invalid'),sessions);
 assert.equal((await c('/feed')).status,200);
 assert.equal((await login(client(),'friend@example.invalid')).status,401);
 const fresh=client();assert.equal((await login(fresh,'friend@example.invalid',{fields:{password:pw}})).status,303);
 assert.equal((await submit(fresh,own,{current:pw,password:'synthetic-only',confirmation:'synthetic-only'})).status,200);
 assert.equal((await login(client(),'friend@example.invalid')).status,303);
 fixture.revoke('friend@example.invalid');assert.equal((await submit(c,own,fields)).status,303);
 assert.ok((fixture.counts['/auth/v1/user']||0)>initial);
});
