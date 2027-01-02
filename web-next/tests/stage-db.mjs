import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFile,readdir } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';

export const school='7612b62c-9db4-46a8-8fb2-77be080e25d1';
export const otherSchool='10000000-0000-0000-0000-000000000002';
export const identities=[
 {id:'00000000-0000-4000-8000-000000000011',email:'approved@example.invalid',name:'Amin (uji)',status:'approved',school},
 {id:'00000000-0000-4000-8000-000000000012',email:'second@example.invalid',name:'Salim (uji)',status:'approved',school},
 {id:'00000000-0000-4000-8000-000000000013',email:'pending@example.invalid',name:'Hasan (uji)',status:'pending',school},
 {id:'00000000-0000-4000-8000-000000000014',email:'outside@example.invalid',name:'Fulan (uji)',status:'approved',school:otherSchool},
 {id:'00000000-0000-4000-8000-000000000015',email:'friend@example.invalid',name:'Ukasyah (uji)',status:'approved',school,readerOnly:true}
];
export const postId=(i)=>'00000000-0000-4000-8000-'+String(i).padStart(12,'0');
export const managementIdentities=[
 {id:postId(1000),email:'directory0@example.invalid',name:'Alumni 00 (uji)',status:'approved',school},
 {id:postId(1001),email:'directory1@example.invalid',name:'Alumni 01 (uji)',status:'approved',school},
 {id:postId(1002),email:'directory2@example.invalid',name:'Alumni 02 (uji)',status:'approved',school}
];
const dir=new URL('../../supabase/',import.meta.url);
const read=p=>readFile(new URL(p,dir),'utf8');

export async function startStageDb(){
 const db=await PGlite.create({extensions:{pgcrypto}});
 try{
  await db.exec(await read('tests/postgres_bootstrap.sql'));
  const migrations=(await readdir(new URL('migrations/',dir))).filter(x=>x.endsWith('.sql')).sort();
  for(const file of migrations){
   // Exact migration SQL except the network extension already replaced by
   // the repository's isolated bootstrap. Never contact a real provider.
   const sql=(await read('migrations/'+file)).replace(/^create extension if not exists pg_net with schema extensions;$/m,'');
   await db.exec(sql);
  }
  // Separately apply draft candidate migration in the isolated database only.
  await db.exec(await readFile(new URL('../draft-migrations/001_web_text_submission_id.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/002_web_dm_submission_id.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/003_web_konsul_bounded.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/004_web_promotion_cas.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/005_web_notifications.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/006_web_mention_search.sql',import.meta.url),'utf8'));
  await db.exec(await readFile(new URL('../draft-migrations/007_web_feed_authors_views.sql',import.meta.url),'utf8'));
  const quotaSecret=randomBytes(32).toString('hex');
  await db.query("insert into vault.decrypted_secrets(name,decrypted_secret) values ('fam_r2_quota_secret',$1)",[quotaSecret]);
  await db.exec("insert into public.schools(id,name) values ('"+otherSchool+"','Other school fixture')");
  for(const x of identities){
   await db.query('insert into auth.users (id,email,email_confirmed_at) values ($1,$2,now())',[x.id,x.email]);
   await db.query('insert into public.memberships (school_id,user_id,display_name,status) values ($1,$2,$3,$4)',[x.school,x.id,x.name,x.status]);
  }
  await db.query("insert into public.fam_announcements(id,school_id,title,body,author_id) values($1,$2,'Pengumuman sekolah lain (uji)','Jangan tampil di FAM',$3)",[postId(8100),otherSchool,identities[3].id]);
  // Synthetic directory rows, no real alumni information. A single synthetic
  // profile has a server-assigned management badge for visibility tests.
  for(let i=0;i<24;i++){
   const id=postId(1000+i),name='Alumni '+String(i).padStart(2,'0')+' (uji)';
   await db.query('insert into auth.users(id,email,email_confirmed_at) values($1,$2,now())',[id,'directory'+i+'@example.invalid']);
   await db.query('insert into public.memberships(school_id,user_id,display_name,status,city,profession,cohort_number,graduation_year) values($1,$2,$3,$4,$5,$6,$7,$8)',[school,id,name,'approved',i===1?'Kab. Banyumas':i===2?'Kabupaten Jepara':i===4?'Kota Jepara':i%2?'Banyumas':'Jepara','Profesi uji',12,2020]);
  }
  await db.query("insert into public.fam_admins(school_id,user_id,management_role) values($1,$2,'super_admin')",[school,postId(1000)]);
  await db.query("insert into public.fam_admins(school_id,user_id,management_role) values($1,$2,'admin'),($1,$3,'moderator')",[school,postId(1001),postId(1002)]);
  // Genuine self-claim trigger in isolated database, not a real signup or push.
  const applicant=postId(1099);
  await db.query('insert into auth.users(id,email,email_confirmed_at) values($1,$2,now())',[applicant,'applicant@example.invalid']);
  await db.transaction(async tx=>{
   await tx.query("select set_config('request.jwt.claim.sub',$1,true)",[applicant]);
   await tx.query("insert into public.memberships(school_id,user_id,display_name,status) values($1,$2,'Calon alumni uji','pending')",[school,applicant]);
  });
  await db.query("update public.memberships set city='Jepara',profession='Pendidik',bio='Bio uji',cohort_number=12,graduation_year=2020 where user_id=$1 and school_id=$2",[identities[0].id,school]);
  await db.query("update public.memberships set city='Jepara' where user_id=any($1::uuid[])",[[identities[1].id,identities[2].id,identities[3].id]]);
  // Existing test bootstrap omits platform storage select grant; use the same
  // test-only grant as supabase/tests/fixtures.sql, not a policy change.
  await db.exec('grant select,insert,update on storage.objects to authenticated; create unique index fixture_storage_path on storage.objects(bucket_id,name)');
  for(const x of identities.filter(x=>x.status==='approved')){
   for(const kind of ['avatar','banner'])await db.query("insert into storage.objects(bucket_id,name,metadata) values('fam-avatars',$1,$2::jsonb)",[x.id+'/'+kind,JSON.stringify({size:'3000',mimetype:'image/webp'})]);
  }
  // Real policies conceal blocked users from each other. Posts remain
  // visible among approved, unblocked same-school users.
  await db.query("insert into public.member_preferences(school_id,user_id,target_id,kind) values($1,$2,$3,'block')",[school,identities[0].id,identities[1].id]);
  for(const [index,x] of identities.entries()){
   if(x.status!=='approved'||x.readerOnly)continue;
   for(let i=0;i<22;i++){
    const body=i===0?'Data khusus pengujian '+x.name:i===1?'Contoh <script>alert(1)</script> & teks': 'Postingan sintetis '+(i+1);
    const created=new Date(Date.UTC(2027,0,1,0,0,59-i)).toISOString();
    await db.query('insert into public.posts(id,school_id,author_id,body,created_at,photo_attached) values($1,$2,$3,$4,$5,$6)',[postId((index+1)*100+i),x.school,x.id,body,created,i===0||i===2||i===3]);
   }
  }
  await db.exec(`update fam_private.quota_metrics set used=1, observed_at=now(), source='provider', mode=0,
    reset_at=case when cadence='capacity' then null else now()+interval '1 day' end
    where scope in ('database','storage','egress','media_read','media_write')`);
  // Only authenticated role, with verified synthetic identity injected as a
  // transaction-local JWT subject. No privileged connection reads on API paths.
  async function asUser(id,sql,args=[]){
   return db.transaction(async tx=>{
    await tx.exec('set local role authenticated');
    await tx.query("select set_config('request.jwt.claim.sub',$1,true)",[id]);
    return (await tx.query(sql,args)).rows;
   });
  }
  return {asUser,quotaSecret,
   asAnon:async(sql,args=[])=>db.transaction(async tx=>{await tx.exec('set local role anon');return (await tx.query(sql,args)).rows;}),
   createAuth:async(id,email)=>db.query('insert into auth.users(id,email) values($1,$2)',[id,email]),
   confirmAuth:async(id)=>db.query('update auth.users set email_confirmed_at=now() where id=$1',[id]),
   seedImport:async(email,row)=>db.query("insert into public.fam_alumni_import_20261222(source_row,email,display_name,nickname,state) values($1,$2,'Import sintetis','Import','ready')",[row,email]),migrationCount:migrations.length,
   setQuotaMode:mode=>db.query('update fam_private.quota_guard set manual_mode=$1',[mode]),
   expirePoll:id=>db.query("update public.posts set poll_closes_at=now()-interval '1 minute' where id=$1 and poll_options is not null",[id]),
   setStorageMode:mode=>db.query("update fam_private.quota_metrics set mode=$1 where metric='storage_bytes'",[mode]),
   setMediaMode:mode=>db.query("update fam_private.quota_metrics set mode=$1 where metric='worker_requests'",[mode]),
   reservations:async()=> (await db.query("select reserved_total from fam_private.quota_metrics where metric='r2_class_b'")).rows[0].reserved_total,
   close:()=>db.close()};
 }catch(e){await db.close();throw e;}
}
