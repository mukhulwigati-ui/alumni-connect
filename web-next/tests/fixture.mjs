import {createServer} from 'node:http';
import {randomBytes,createHmac,createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {validPhoto,handleMedia} from '../../cloudflare/media.mjs';
import {handlePublicSharing} from '../../cloudflare/public-sharing.mjs';
import {startStageDb,school,identities,managementIdentities,postId} from './stage-db.mjs';

const password='synthetic-only';
const b64=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
function user(x){return {id:x.id,email:x.email,aud:'authenticated',role:'authenticated',app_metadata:{},user_metadata:{},created_at:'2000-01-01T00:00:00Z'};}
export async function startFixture(port=0) {
 const stage=await startStageDb();
 const originalFetch=globalThis.fetch,originalCaches=globalThis.caches,publicCache=new Map();
 let linkMode='normal',redirectProxy=false;
 const syntheticPublisher='https://radio-public.example.org',syntheticDb='https://fixture-db.example.org';
 const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==','base64');
 globalThis.caches={default:{match:async key=>publicCache.get(key.url)?.clone(),put:async(key,value)=>publicCache.set(key.url,value.clone())}};
 globalThis.fetch=async(target,options={})=>{
  const dest=new URL(target instanceof Request?target.url:target);
  if(dest.protocol==='http:'&&dest.hostname==='127.0.0.1')return originalFetch(target,options);
  if(dest.origin===syntheticDb&&dest.pathname==='/rest/v1/rpc/fam_public_post'){
   counts['link.public_rpc']=(counts['link.public_rpc']||0)+1;
   const f=JSON.parse(options.body||'{}');
   if(!uuid.test(f.post_id)||Object.keys(f).length!==1||options.headers.Authorization)throw Error('Invalid public fixture request');
   return Response.json(await stage.asAnon('select * from public.fam_public_post($1::uuid)',[f.post_id]));
  }
  if(dest.origin===syntheticPublisher){
   counts['link.external']=(counts['link.external']||0)+1;
   const headers=new Headers(options.headers);if(['authorization','cookie','referer','apikey'].some(k=>headers.has(k))||options.redirect!=='manual')throw Error('Credentialed fixture publisher request');
   if(dest.pathname==='/news')return new Response('<html><head><meta content="Radio &amp; kajian sintetis" property="og:title"><meta property="og:image" content="/thumb.png"></head></html>',{headers:{'content-type':'text/html; charset=utf-8'}});
   if(dest.pathname==='/thumb.png')return new Response(png,{headers:{'content-type':'image/png'}});
  }
  throw Error('Synthetic fixture refused all other network targets');
 };
 const secret=randomBytes(32), sessions=new Map(), counts={}, newAccounts=new Map(), confirmations=new Map(), passwordFailures=new Set();
 let nextAccount=20000;
 const createConfirmation=(x,type,challenge,redirectTo)=>{
  const code=randomBytes(32).toString('base64url');
  let pkce=null;
  if(challenge?.code_challenge&&typeof redirectTo==='string'){
   const u=new URL(redirectTo),flowId=u.searchParams.get('sb_flow_id');
   if(u.protocol!=='http:'||u.hostname!=='127.0.0.1'||u.pathname!=='/auth/confirm'||u.searchParams.get('purpose')!==type||!/^[A-Za-z0-9_-]{8,64}$/.test(flowId||'')||challenge.code_challenge_method!=='s256'||!/^[A-Za-z0-9_-]{43}$/.test(challenge.code_challenge))throw Error('Invalid PKCE challenge');
   pkce={code:randomBytes(24).toString('base64url'),flowId,challenge:challenge.code_challenge};
  }
  confirmations.set(x.email,{code,type,x,expires:Date.now()+600000,pkce});return code;
 };
 const session=x=>({access_token:token(x),refresh_token:randomBytes(24).toString('hex'),expires_in:3600,token_type:'bearer',user:user(x)});
 const media=new Map(),profiles=new Map();
 // Real image files are synthetic, held privately in a fake R2 binding.
 for(const [idx,x] of identities.entries()){
  if(x.status!=='approved'||x.readerOnly)continue;
  for(const [i,name] of [[0,'portrait'],[2,'landscape'],[3,'square']]){
   media.set('posts/'+postId((idx+1)*100+i)+'/photo',await readFile(new URL('./media/'+name+'.webp',import.meta.url)));
  }
 }
 for(const x of identities.filter(x=>x.status==='approved'))for(const [kind,name] of [['avatar','square'],['banner','landscape']])profiles.set(x.id+'/'+kind,await readFile(new URL('./media/'+name+'.webp',import.meta.url)));
 let url='';
 const metadata=new Map();
 const bucket={head:async key=>media.has(key)?{customMetadata:metadata.get(key)||{}}:null,get:async(key)=>{
  counts['bucket.get']=(counts['bucket.get']||0)+1;
  const bytes=media.get(key);return bytes?{body:new Uint8Array(bytes),size:bytes.length,httpMetadata:{contentType:'image/webp'}}:null;
 },put:async(key,bytes,opts)=>{
   if(media.has(key))return null;
   if(opts?.httpMetadata?.contentType!=='image/webp')return null;
   counts['bucket.put']=(counts['bucket.put']||0)+1;media.set(key,Buffer.from(bytes));metadata.set(key,opts.customMetadata||{});return {etag:'fixture'};
 }};

 function token(x){
  const header=b64({alg:'HS256',typ:'JWT'}), payload=b64({sub:x.id,email:x.email,role:'authenticated',aud:'authenticated',jti:randomBytes(16).toString('hex'),exp:Math.floor(Date.now()/1000)+3600,iat:Math.floor(Date.now()/1000)});
  const body=header+'.'+payload; const value=body+'.'+createHmac('sha256',secret).update(body).digest('base64url');
  sessions.set(value,x);return value;
 }
 // Deliberately small REST contract. Projection identifiers are selected from
 // fixed allowlists; all values, filters and writes are bound SQL parameters.
 const postColumns=['id','author_id','body','created_at','photo_attached','is_public','is_repost','original_post_id','poll_options','poll_closes_at','school_id','web_submission_id','status_id','view_count'];
 const commentColumns=['id','post_id','parent_id','author_id','body','created_at','photo_attached','photo_key','view_count'];
 const projection=(u,allowed)=>{const list=(u.searchParams.get('select')||'id').split(',');if(list.some(v=>!allowed.includes(v)))throw Error('Invalid projection');return list.join(',');};
 const respondRows=(req,send,rows,status=200)=>send(status,(req.headers.accept||'').includes('application/vnd.pgrst.object+json')?rows[0]??null:rows);
 const eq=(p,key)=>{const v=p.get(key);if(!v?.startsWith('eq.')||!uuid.test(v.slice(3)))throw Error('Invalid fixture filter');return v.slice(3)};
 const server=createServer(async(req,res)=>{
  const u=new URL(req.url,'http://localhost'), route=u.pathname;
  counts[route]=(counts[route]||0)+1;
  const send=(status,body)=>{res.writeHead(status,{'content-type':'application/json','cache-control':'no-store'});res.end(JSON.stringify(body));};
  try {
   if(redirectProxy&&(/^(?:\/media\/(?:photos|comment-photos|bulletin-photos)\/|\/storage\/v1\/object\/fam-avatars\/|\/link-preview\/)/.test(route))){res.writeHead(302,{location:url+'/redirect-target'});return res.end();}
   let body={};if((req.method==='POST'||req.method==='PATCH'||req.method==='PUT'&&route==='/auth/v1/user')&&!(req.method==='POST'&&route.startsWith('/storage/v1/object/fam-avatars/'))){try{let raw='';for await(const chunk of req){if(raw.length>65536)throw Error('large');raw+=chunk;}body=JSON.parse(raw||'{}');}catch{return send(400,{message:'bad fixture request'});}}
   if((route.startsWith('/media/photos/')||route.startsWith('/media/bulletin-photos/')||route.startsWith('/media/comment-photos/'))&&['GET','PUT'].includes(req.method)){
    let bytes;if(req.method==='PUT'){const chunks=[];let size=0;for await(const chunk of req){size+=chunk.length;if(size>2*1024*1024)return send(413,{message:'Exceeded cap'});chunks.push(chunk);}bytes=Buffer.concat(chunks);}
    const response=await handleMedia(new Request(url+req.url,{method:req.method,headers:{authorization:req.headers.authorization||'',...(bytes?{'content-type':req.headers['content-type']||'','content-length':String(bytes.length)}:{})},body:bytes}),{
     MEDIA_BUCKET:bucket,SUPABASE_URL:url,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_fixture_test',MEDIA_QUOTA_SECRET:stage.quotaSecret,MEDIA_QUOTA_MODE:'normal',MEDIA_UPLOADS:'true'
    });
    res.writeHead(response.status,Object.fromEntries(response.headers));return res.end(Buffer.from(await response.arrayBuffer()));
   }
   if(route.startsWith('/link-preview/')&&req.method==='GET'){
    counts['link.worker']=(counts['link.worker']||0)+1;
    if(req.headers.authorization||req.headers.cookie||u.search)return send(400,{message:'Unexpected link credentials'});
    if(linkMode==='oversize')return send(200,{payload:'x'.repeat(540000)});
    if(linkMode==='wrong-target')return send(200,{url:'https://evil.example.org/',host:'evil.example.org',title:'Forged'});
    if(linkMode==='bad-image')return send(200,{url:syntheticPublisher+'/news',host:'radio-public.example.org',title:'Title only',image:Buffer.from('<svg onload=alert(1)>').toString('base64')});
    const response=await handlePublicSharing(new Request('https://fam-media-api.mukhulwigati.workers.dev'+route),{FAM_PUBLIC_SHARING:'true',SUPABASE_URL:syntheticDb,SUPABASE_PUBLISHABLE_KEY:'synthetic-public-key',MEDIA_QUOTA_MODE:linkMode==='limited'?'limited':'normal'});
    if(!response)return send(404,{message:'Unavailable'});
    res.writeHead(response.status,Object.fromEntries(response.headers));return res.end(Buffer.from(await response.arrayBuffer()));
   }
   if(route==='/auth/v1/signup'){
    if(typeof body.email!=='string'||!body.email.endsWith('@example.invalid')||typeof body.password!=='string'||body.password.length<10)return send(400,{code:'validation_failed',message:'Invalid fixture account'});
    if(!newAccounts.has(body.email)&&![...identities,...managementIdentities].some(a=>a.email===body.email)){
     const x={id:postId(nextAccount++),email:body.email,password:body.password,confirmed:false};newAccounts.set(x.email,x);
     await stage.createAuth(x.id,x.email);createConfirmation(x,'signup',body,u.searchParams.get('redirect_to'));return send(200,user(x));
    }
    return send(400,{code:'user_already_exists',message:'Account exists'});
   }
   if(route==='/auth/v1/resend'||route==='/auth/v1/recover'){
    const x=newAccounts.get(body.email);if(x&&(route.endsWith('/recover')?x.confirmed:!x.confirmed))createConfirmation(x,route.endsWith('/recover')?'recovery':'signup',body,u.searchParams.get('redirect_to'));return send(200,{});
   }
   if(route==='/auth/v1/verify'){
    const found=[...confirmations.values()].find(v=>v.code===body.token_hash&&v.type===body.type&&v.expires>Date.now());
    if(!found)return send(400,{code:'otp_expired',message:'Invalid code'});
    confirmations.delete(found.x.email);found.x.confirmed=true;await stage.confirmAuth(found.x.id);return send(200,session(found.x));
   }
   if(route==='/auth/v1/token'&&u.searchParams.get('grant_type')==='pkce'){
    const found=[...confirmations.values()].find(v=>v.pkce?.code===body.auth_code&&v.expires>Date.now());
    if(!found||typeof body.code_verifier!=='string'||createHash('sha256').update(body.code_verifier).digest('base64url')!==found.pkce.challenge)return send(400,{code:'bad_code_verifier',message:'Invalid PKCE proof'});
    confirmations.delete(found.x.email);found.x.confirmed=true;await stage.confirmAuth(found.x.id);return send(200,session(found.x));
   }
   if(route==='/auth/v1/token'&&u.searchParams.get('grant_type')==='password') {
    const x=[...identities,...managementIdentities].find(x=>x.email===body.email)||newAccounts.get(body.email);
    if(!x||x.confirmed===false||body.password!==(x.password||password)) return send(400,{error:'invalid_grant',message:'Invalid login credentials'});
    return send(200,{access_token:token(x),refresh_token:randomBytes(24).toString('hex'),expires_in:3600,token_type:'bearer',user:user(x)});
   }
   const auth=(req.headers.authorization||'').replace(/^Bearer /,'');
   const x=sessions.get(auth);
   if(!x) return send(401,{message:'Unauthorized'});
   if(route==='/auth/v1/user'&&req.method==='PUT'){
    if(passwordFailures.has(x.email))return send(400,{code:'weak_password',message:'Fixture rejected password'});
    if((!newAccounts.has(x.email)&&body.current_password==null)||typeof body.password!=='string'||body.password.length<10||Object.keys(body).some(k=>!['password','current_password','code_challenge','code_challenge_method'].includes(k))||body.code_challenge!=null||body.code_challenge_method!=null||body.current_password!=null&&body.current_password!==(x.password||password))return send(400,{code:'validation_failed',message:'Fixture password rejected'});
    x.password=body.password;return send(200,user(x));
   }
   if(route==='/auth/v1/user')return send(200,user(x));
   if(route==='/auth/v1/logout'){const scope=u.searchParams.get('scope');if(scope!=='local')return send(400,{message:'Only local logout in fixture'});sessions.delete(auth);return send(200,{});}
   if(route==='/rest/v1/rpc/fam_claim_imported_alumni'){
    if(Object.keys(body).length)return send(400,{message:'No claim arguments allowed'});
    return send(200,(await stage.asUser(x.id,'select public.fam_claim_imported_alumni() as value'))[0].value);
   }
   if(route==='/rest/v1/rpc/fam_web_mention_search'){
    return send(200,await stage.asUser(x.id,'select * from public.fam_web_mention_search($1::uuid,$2::text)',[body.sid,body.query_text]));
   }
   if(route==='/rest/v1/rpc/fam_web_notifications'){
    return send(200,(await stage.asUser(x.id,'select public.fam_web_notifications($1::uuid,$2::integer,$3::boolean) as value',[body.sid,body.page_offset??0,body.badge_only??false]))[0].value);
   }
   if(route==='/rest/v1/rpc/fam_web_open_notification'){
    return send(200,(await stage.asUser(x.id,'select public.fam_web_open_notification($1::uuid,$2::text,$3::uuid) as value',[body.sid,body.notice_kind,body.notice_id]))[0].value);
   }
   if(route==='/rest/v1/rpc/fam_quota_mode')return send(200,(await stage.asUser(x.id,'select public.fam_quota_mode() as value'))[0].value);
   if(route==='/rest/v1/rpc/fam_media_quota_mode')return send(200,(await stage.asUser(x.id,'select public.fam_media_quota_mode($1::boolean) as value',[body.writing===true]))[0].value);
   if(route==='/rest/v1/rpc/fam_terms_receipt'){
    const rows=await stage.asUser(x.id,'select public.fam_terms_receipt($1::uuid,$2::text,$3::boolean) as value',[body.sid,body.version_id,body.accept_now]);
    return send(200,rows[0].value);
   }
   if(route==='/rest/v1/rpc/fam_poll_results'){
    if(!Array.isArray(body.ids)||body.ids.length>30||body.ids.some(id=>!uuid.test(id)))return send(400,{message:'Invalid poll IDs'});
    return send(200,await stage.asUser(x.id,'select * from public.fam_poll_results($1::uuid[])',[body.ids]));
   }
   if(route==='/rest/v1/post_poll_votes'&&req.method==='POST'){
    if(Object.keys(body).some(k=>!['post_id','choice'].includes(k)))return send(400,{message:'Invalid vote'});
    await stage.asUser(x.id,'insert into public.post_poll_votes(post_id,choice) values($1,$2)',[body.post_id,body.choice]);return send(201,[]);
   }
   if(route==='/rest/v1/rpc/fam_post_metrics'){
    if(!Array.isArray(body.ids)||body.ids.length>30||body.ids.some(id=>!uuid.test(id)))return send(400,{message:'Invalid metric IDs'});
    return send(200,await stage.asUser(x.id,'select * from public.fam_post_metrics($1::uuid[])',[body.ids]));
   }
   if(route==='/rest/v1/rpc/fam_profile_management_badge'){
    return send(200,(await stage.asUser(x.id,'select public.fam_profile_management_badge($1::uuid,$2::uuid) as value',[body.sid,body.target_id]))[0].value);
   }
   if(route==='/rest/v1/rpc/fam_web_feed_authors'){
    return send(200,await stage.asUser(x.id,'select * from public.fam_web_feed_authors($1::uuid,$2::uuid[])',[body.sid,body.target_ids]));
   }
   if(route==='/rest/v1/rpc/fam_web_record_comment_views'){
    return send(200,await stage.asUser(x.id,'select * from public.fam_web_record_comment_views($1::uuid,$2::uuid[])',[body.sid,body.ids]));
   }
   if(route==='/rest/v1/rpc/fam_web_record_views'){
    return send(200,await stage.asUser(x.id,'select * from public.fam_web_record_views($1::uuid,$2::uuid[])',[body.sid,body.ids]));
   }
   if(route==='/rest/v1/rpc/fam_feed_management_badges'){
    return send(200,await stage.asUser(x.id,'select * from public.fam_feed_management_badges($1::uuid,$2::uuid[])',[body.sid,body.target_ids]));
   }
   if(route==='/rest/v1/rpc/fam_set_pinned_post'){
    return send(200,(await stage.asUser(x.id,'select public.fam_set_pinned_post($1::uuid,$2::uuid) as value',[body.sid,body.pid]))[0].value);
   }
   if(route==='/storage/v1/object/sign/fam-avatars'){
    const paths=body.paths;
    if(!Array.isArray(paths)||paths.length>50||paths.some(p=>typeof p!=='string'||!/^([0-9a-f-]+)\/(avatar|banner)$/.test(p)))return send(400,{message:'Invalid fixture path'});
    const rows=await stage.asUser(x.id,"select name from storage.objects where bucket_id='fam-avatars' and name=any($1::text[])",[paths]);
    const allowed=new Set(rows.map(row=>row.name));
    // No real signed URLs are issued in fixture. Mimic availability contract only.
    return send(200,paths.map(path=>({path,error:allowed.has(path)?null:'Unavailable',signedURL:allowed.has(path)?'/object/sign/fam-avatars/'+path+'?token=synthetic-discard-only':null})));
   }
   const profileMedia=/^\/storage\/v1\/object\/fam-avatars\/([0-9a-f-]+)\/(avatar|banner)$/.exec(route);
   if(profileMedia){
    if(!uuid.test(profileMedia[1]))return send(404,{message:'Unavailable'});
    const path=profileMedia[1]+'/'+profileMedia[2];
    if(req.method==='POST'){
     if(req.headers['content-type']!=='image/webp'||req.headers['x-upsert']!=='true')return send(400,{message:'Invalid fixture upload'});
     const chunks=[];let size=0;for await(const chunk of req){size+=chunk.length;if(size>2*1024*1024)return send(413,{message:'Too large'});chunks.push(chunk);}
     const bytes=Buffer.concat(chunks);
     if(!validPhoto(new Uint8Array(bytes),'image/webp'))return send(415,{message:'Invalid photo'});
     const rows=await stage.asUser(x.id,"insert into storage.objects(bucket_id,name,metadata) values('fam-avatars',$1,$2::jsonb) on conflict(bucket_id,name) do update set metadata=excluded.metadata returning id",[path,JSON.stringify({size:String(size),mimetype:'image/webp'})]);
     if(rows.length!==1)return send(403,{message:'Denied by storage policy'});
     profiles.set(path,bytes);counts['storage.put']=(counts['storage.put']||0)+1;return send(200,{Id:rows[0].id,Key:'fam-avatars/'+path});
    }
    const rows=await stage.asUser(x.id,"select id from storage.objects where bucket_id='fam-avatars' and name=$1",[path]);
    const bytes=profiles.get(path);if(!rows.length||!bytes)return send(404,{message:'Unavailable'});
    counts['storage.get']=(counts['storage.get']||0)+1;
    res.writeHead(200,{'content-type':'image/webp','content-length':bytes.length,'cache-control':'no-store'});return res.end(bytes);
   }
   const dmRpc={
    'fam_dm_threads':['select public.fam_dm_threads($1::uuid,$2::int) as value',['sid','page_offset']],
    'fam_dm_unread':['select public.fam_dm_unread($1::uuid) as value',['sid']],
    'fam_dm_read':['select public.fam_dm_read($1::uuid,$2::uuid,$3::bigint) as value',['sid','peer','before_id']],
    'fam_dm_mark_read':['select public.fam_dm_mark_read($1::uuid,$2::uuid,$3::bigint) as value',['sid','peer','through_id']],
    'fam_dm_send_web':['select public.fam_dm_send_web($1::uuid,$2::uuid,$3::text,$4::uuid) as value',['sid','peer','message_text','submission_id']],
    'fam_dm_send':['select public.fam_dm_send($1::uuid,$2::uuid,$3::text) as value',['sid','peer','message_text']],
    'fam_dm_delete':['select public.fam_dm_delete($1::uuid,$2::uuid,$3::bigint,$4::boolean) as value',['sid','peer','mid','for_all']],
    'fam_dm_report':['select public.fam_dm_report($1::uuid,$2::bigint,$3::text) as value',['sid','mid','why']],
    'fam_dm_removed':['select public.fam_dm_removed($1::uuid,$2::uuid,$3::bigint[]) as value',['sid','peer','mids']]
   };
   const rpc=route.startsWith('/rest/v1/rpc/')?route.slice(13):'';
   if(Object.hasOwn(dmRpc,rpc)){
    const [sql,keys]=dmRpc[rpc];const rows=await stage.asUser(x.id,sql,keys.map(k=>body[k]??null));
    return send(200,rows[0]?.value??null);
   }
   const managementRpc={
    fam_management_role:['uuid',['sid'],true],
    fam_quota_dashboard:['uuid',['sid'],true],
    fam_set_media_quota_override:['uuid,int,text',['sid','requested_mode','reason'],true],
    fam_web_konsul_groups:['uuid,text,int',['sid','search_term','page_offset']],
    fam_web_update_promotion:['uuid,uuid,text,text',['sid','pid','expected_hash','new_body'],true],
    fam_web_konsul_members:['uuid,text,int',['sid','city_key','page_offset']],
    fam_web_konsul_posts:['uuid,text,text,timestamptz,uuid',['sid','city_key','kind','before_time','before_id']],
    fam_manage_post:['uuid,text,text',['pid','action','new_body'],true],
    fam_report_post:['uuid,text',['pid','why'],true],
    fam_report_profile:['uuid,uuid,text',['sid','target','why'],true],
    fam_management_summary:['uuid',['sid'],true],
    fam_pending:['uuid,int',['sid','page_offset']],
    fam_management_members:['uuid,int',['sid','page_offset']],
    fam_management_audit:['uuid,bigint',['sid','before_id']],
    fam_my_resolved_reports:['uuid,int',['sid','page_offset']],
    fam_reports_pending:['uuid',['sid']],
    fam_pending_comment_reports:['uuid',['sid']],
    fam_pending_profile_reports:['uuid',['sid']],
    fam_dm_reports_pending:['uuid',['sid'],true],
    fam_decide:['uuid,uuid,text',['sid','target','decision'],true],
    fam_change_management_role:['uuid,uuid,text,text',['sid','target_id','requested_role','reason'],true],
    fam_resolve_report:['uuid,bigint',['sid','rid'],true],
    fam_remove_reported_post:['uuid,bigint',['sid','rid'],true],
    fam_act_comment_report:['uuid,bigint,text',['sid','rid','decision'],true],
    fam_resolve_profile_report:['uuid,bigint',['sid','rid'],true],
    fam_dm_resolve_report:['uuid,bigint',['sid','rid'],true],
   };
   if(Object.hasOwn(managementRpc,rpc)){
    const [types,keys,scalar]=managementRpc[rpc],args=types.split(',').map((t,i)=>'$'+(i+1)+'::'+t).join(',');
    const rows=await stage.asUser(x.id,scalar?'select public.'+rpc+'('+args+') as value':'select * from public.'+rpc+'('+args+')',keys.map(k=>body[k]??null));
    return send(200,scalar?rows[0]?.value??null:rows);
   }
   if(route==='/rest/v1/fam_registration_notifications'){
    const sid=eq(u.searchParams,'school_id');
    if(req.method==='PATCH'){
     if(Object.keys(body).join(',')!=='read_at'||!Number.isFinite(Date.parse(body.read_at)))return send(400,{message:'Invalid update'});
     await stage.asUser(x.id,'update public.fam_registration_notifications set read_at=$1 where school_id=$2 and id=$3 and read_at is null',[body.read_at,sid,eq(u.searchParams,'id')]);return send(200,[]);
    }
    const cols=projection(u,['id','registration_status','created_at','read_at']),offset=Number(u.searchParams.get('offset')||0),limit=Number(u.searchParams.get('limit'));
    if(!Number.isInteger(offset)||offset<0||offset>60000||!Number.isInteger(limit)||limit<1||limit>30)return send(400,{message:'Invalid paging'});
    return send(200,await stage.asUser(x.id,'select '+cols+' from public.fam_registration_notifications where school_id=$1 and ($4::boolean is false or read_at is null) order by created_at desc,id desc limit $2 offset $3',[sid,limit,offset,u.searchParams.get('read_at')==='is.null']));
   }
   const bulletinRpc={
    fam_is_admin:['uuid',['sid']],
    fam_reserve_bulletin_photo:['text,uuid,uuid',['kind','target_id','previous_key']],
    fam_set_bulletin_photo:['text,uuid,uuid,uuid,text',['kind','target_id','new_key','previous_key','proof']]
   };
   if(Object.hasOwn(bulletinRpc,rpc)){
    const [types,keys]=bulletinRpc[rpc],args=types.split(',').map((t,i)=>'$'+(i+1)+'::'+t).join(',');
    const rows=await stage.asUser(x.id,'select public.'+rpc+'('+args+') as value',keys.map(k=>body[k]??null));return send(200,rows[0]?.value??null);
   }
   if(['/rest/v1/fam_announcements','/rest/v1/alumni_events'].includes(route)){
    const table=route.endsWith('fam_announcements')?'fam_announcements':'alumni_events',agenda=table==='alumni_events';
    const fields=['id','school_id','title','body','created_at','photo_key',...(agenda?['location','starts_at','ends_at']:[])],columns=projection(u,fields);
    if(req.method==='POST'||req.method==='PATCH'){
     const keys=Object.keys(body),allowed=['title','body',...(agenda?['location','starts_at','ends_at']:[]),...(req.method==='POST'?['school_id']:[])];
     if(!keys.length||keys.some(k=>!allowed.includes(k)))return send(400,{message:'Invalid fields'});
     let sql,args;
     if(req.method==='POST'){sql='insert into public.'+table+'('+keys.join(',')+') values('+keys.map((k,i)=>'$'+(i+1)).join(',')+') returning '+columns;args=keys.map(k=>body[k]);}
     else{sql='update public.'+table+' set '+keys.map((k,i)=>k+'=$'+(i+3)).join(',')+' where school_id=$1 and id=$2 returning '+columns;args=[eq(u.searchParams,'school_id'),eq(u.searchParams,'id'),...keys.map(k=>body[k])];}
     const rows=await stage.asUser(x.id,sql,args);return respondRows(req,send,rows,req.method==='POST'?201:200);
    }
    if(req.method==='DELETE')return respondRows(req,send,await stage.asUser(x.id,'delete from public.'+table+' where school_id=$1 and id=$2 returning '+columns,[eq(u.searchParams,'school_id'),eq(u.searchParams,'id')]));
    const sid=u.searchParams.has('school_id')?eq(u.searchParams,'school_id'):null;
    if(u.searchParams.has('id'))return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.'+table+' where id=$1 and ($2::uuid is null or school_id=$2) limit 1',[eq(u.searchParams,'id'),sid]));
    const offset=Number(u.searchParams.get('offset')||0),limit=Number(u.searchParams.get('limit')),order=u.searchParams.get('order'),or=u.searchParams.get('or');
    if(!Number.isInteger(offset)||offset<0||offset>20000||!Number.isInteger(limit)||limit<1||limit>21||!sid)return send(400,{message:'Invalid paging'});
    let sql='select '+columns+' from public.'+table+' where school_id=$1',args=[sid,limit,offset];
    if(agenda){
     const m=/^\(ends_at\.(lt|gte)\.([^,]+),and\(ends_at\.is\.null,starts_at\.\1\.([^,]+)\)\)$/.exec(or||'');
     if(!m||m[2]!==m[3]||!Number.isFinite(Date.parse(m[2])))return send(400,{message:'Invalid date filter'});
     sql+=' and coalesce(ends_at,starts_at) '+(m[1]==='lt'?'<':'>=')+' $4::timestamptz';args.push(m[2]);
    }
    const direction=agenda&&order==='starts_at.asc,id.asc'?'asc':'desc',field=agenda?'starts_at':'created_at';
    return respondRows(req,send,await stage.asUser(x.id,sql+' order by '+field+' '+direction+',id '+direction+' limit $2 offset $3',args));
   }
   if(route==='/rest/v1/rpc/fam_member_preferences'){
    const offset=Number(u.searchParams.get('offset')||0),limit=Number(u.searchParams.get('limit')||31);
    if(!Number.isInteger(offset)||offset<0||offset>9990||!Number.isInteger(limit)||limit<1||limit>31)return send(400,{message:'Invalid preference bounds'});
    return send(200,await stage.asUser(x.id,'select * from public.fam_member_preferences($1::uuid) limit $2 offset $3',[body.sid,limit,offset]));
   }
   if(route==='/rest/v1/member_preferences'){
    if(req.method==='GET'){
     const kind=u.searchParams.get('kind')?.slice(3);if(!['block','mute'].includes(kind))return send(400,{message:'Invalid fixture kind'});
     return respondRows(req,send,await stage.asUser(x.id,'select kind from public.member_preferences where school_id=$1 and user_id=$2 and target_id=$3 and kind=$4',[eq(u.searchParams,'school_id'),eq(u.searchParams,'user_id'),eq(u.searchParams,'target_id'),kind]));
    }
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['school_id','target_id','kind'].includes(k)))return send(400,{message:'Invalid fixture field'});
     await stage.asUser(x.id,'insert into public.member_preferences(school_id,target_id,kind) values($1,$2,$3)',[body.school_id,body.target_id,body.kind]);return send(201,[]);
    }
    if(req.method==='DELETE'){
     const kind=u.searchParams.get('kind')?.slice(3);
     await stage.asUser(x.id,'delete from public.member_preferences where school_id=$1 and user_id=$2 and target_id=$3 and kind=$4',[eq(u.searchParams,'school_id'),eq(u.searchParams,'user_id'),eq(u.searchParams,'target_id'),kind]);return send(200,[]);
    }
    return send(405,{message:'Not allowed'});
   }
   if(route==='/rest/v1/rpc/fam_reserve_r2'){
    const rows=await stage.asUser(x.id,'select public.fam_reserve_r2($1::integer,$2::bigint,$3::text) as value',[body.bytes,body.sent_at,body.signature]);
    return send(200,rows[0].value);
   }
   if(route==='/rest/v1/memberships'){
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['school_id','user_id','display_name','graduation_year','cohort_number','city','profession'].includes(k)))return send(400,{message:'Invalid membership field'});
     await stage.asUser(x.id,'insert into public.memberships(school_id,user_id,display_name,graduation_year,cohort_number,city,profession) values($1,$2,$3,$4,$5,$6,$7)',[body.school_id,body.user_id,body.display_name,body.graduation_year,body.cohort_number,body.city,body.profession]);return send(201,[]);
    }
    const sid=eq(u.searchParams,'school_id');
    const allowed=['user_id','display_name','status','nickname','mention_handle','graduation_year','cohort_number','city','profession','bio','pinned_post_id','gender','whatsapp_number'];
    const columns=projection(u,allowed);
    if(req.method==='PATCH'){
     const writable=['display_name','nickname','mention_handle','bio','city','profession','cohort_number','graduation_year','gender','whatsapp_number'];
     const keys=Object.keys(body);if(!keys.length||keys.some(k=>!writable.includes(k)))return send(400,{message:'Invalid fixture field'});
     const assignments=keys.map((k,i)=>k+'=$'+(i+3)).join(',');
     return respondRows(req,send,await stage.asUser(x.id,'update public.memberships set '+assignments+" where school_id=$1 and user_id=$2 and status='approved' returning "+columns,[sid,eq(u.searchParams,'user_id'),...keys.map(k=>body[k])]));
    }
    if(u.searchParams.get('user_id')?.startsWith('eq.')){
     const rows=await stage.asUser(x.id,'select '+columns+' from public.memberships where school_id=$1 and user_id=$2 and ($3::text is null or status=$3)',[sid,eq(u.searchParams,'user_id'),u.searchParams.get('status')==='eq.approved'?'approved':null]);
     return respondRows(req,send,rows);
    }
    const filter=u.searchParams.get('user_id')||'';
    if(filter.startsWith('in.(')&&filter.endsWith(')')){
     const ids=filter.slice(4,-1).split(',');
     if(ids.length>31||!ids.length||ids.some(v=>!uuid.test(v)))return send(400,{message:'Invalid fixture filter'});
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+" from public.memberships where school_id=$1 and status='approved' and user_id=any($2::uuid[])",[sid,ids]));
    }
    const offset=Number(u.searchParams.get('offset')||0),limit=Number(u.searchParams.get('limit'));
    if(!Number.isInteger(offset)||offset<0||offset>10000||!Number.isInteger(limit)||limit<1||limit>21)return send(400,{message:'Invalid fixture bounds'});
    const conditions=[];const values=[sid];
    for(const col of ['mention_handle','cohort_number','graduation_year']){
     const value=u.searchParams.get(col);if(!value)continue;
     const exact=value.slice(3);if(!value.startsWith('eq.')||!(col==='mention_handle'?/^[a-z0-9_]{3,30}$/.test(exact):/^\d{1,4}$/.test(exact)))return send(400,{message:'Invalid filter'});
     values.push(col==='mention_handle'?exact:Number(exact));conditions.push(col+'=$'+values.length);
    }
    const or=u.searchParams.get('or');if(or){
     const alternatives=[];
     for(const part of or.slice(1,-1).split(',')){
      const match=/^(display_name|city|profession)\.ilike\.%([\p{L}\p{N} ]{1,80})%$/u.exec(part);
      const exact=/^(mention_handle|cohort_number|graduation_year)\.eq\.([a-z0-9_]+)$/.exec(part);
      if(match){values.push('%'+match[2]+'%');alternatives.push(match[1]+' ilike $'+values.length);}
      else if(exact){values.push(exact[1]==='mention_handle'?exact[2]:Number(exact[2]));alternatives.push(exact[1]+'=$'+values.length);}
      else return send(400,{message:'Invalid fixture search'});
     }
     conditions.push('('+alternatives.join(' or ')+')');
    }
    values.push(limit,offset);
    const sql='select '+columns+" from public.memberships where school_id=$1 and status='approved'"+(conditions.length?' and '+conditions.join(' and '):'')+' order by display_name,user_id limit $'+(values.length-1)+' offset $'+values.length;
    return respondRows(req,send,await stage.asUser(x.id,sql,values));
   }
   if(route==='/rest/v1/posts'){
    const columns=projection(u,postColumns);
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['school_id','body','is_public','web_submission_id','is_repost','original_post_id','poll_options','poll_closes_at'].includes(k)))return send(400,{message:'Unsupported fixture field'});
     const rows=await stage.asUser(x.id,'insert into public.posts(school_id,body,is_public,web_submission_id,is_repost,original_post_id,poll_options,poll_closes_at) values($1,$2,$3,$4,$5,$6,$7::text[],$8::timestamptz) returning '+columns,[body.school_id,body.body,body.is_public??false,body.web_submission_id??null,body.is_repost??false,body.original_post_id??null,body.poll_options??null,body.poll_closes_at??null]);
     return respondRows(req,send,rows,201);
    }
    if(req.method==='PATCH'){
     if(Object.keys(body).join(',')==='is_public'&&typeof body.is_public==='boolean'){
      return respondRows(req,send,await stage.asUser(x.id,'update public.posts set is_public=$1 where id=$2 and school_id=$3 and author_id=$4 and not is_repost returning '+columns,[body.is_public,eq(u.searchParams,'id'),eq(u.searchParams,'school_id'),eq(u.searchParams,'author_id')]));
     }
     if(Object.keys(body).join(',')!=='photo_attached'||body.photo_attached!==true)return send(400,{message:'Invalid attachment'});
     return respondRows(req,send,await stage.asUser(x.id,'update public.posts set photo_attached=true where id=$1 returning '+columns,[eq(u.searchParams,'id')]));
    }
    if(u.searchParams.has('status_id')){
     const value=u.searchParams.get('status_id')||'';
     if(!/^eq\.[1-9][0-9]{0,18}$/.test(value))return send(400,{message:'Invalid status ID'});
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and status_id=$2::bigint limit 1',[eq(u.searchParams,'school_id'),value.slice(3)]));
    }
    const idFilter=u.searchParams.get('id')||'';
    if(idFilter.startsWith('in.(')&&idFilter.endsWith(')')){
     const ids=idFilter.slice(4,-1).split(',');
     if(!ids.length||ids.length>30||ids.some(v=>!uuid.test(v)))return send(400,{message:'Invalid original IDs'});
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and not is_repost and id=any($2::uuid[]) limit 30',[eq(u.searchParams,'school_id'),ids]));
    }
    if(u.searchParams.has('original_post_id')&&u.searchParams.get('is_repost')==='eq.true'){
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and author_id=$2 and original_post_id=$3 and is_repost',[eq(u.searchParams,'school_id'),eq(u.searchParams,'author_id'),eq(u.searchParams,'original_post_id')]));
    }
    if(u.searchParams.has('web_submission_id')){
     const rows=await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and author_id=$2 and web_submission_id=$3',[eq(u.searchParams,'school_id'),eq(u.searchParams,'author_id'),eq(u.searchParams,'web_submission_id')]);
     return respondRows(req,send,rows);
    }
    if(u.searchParams.get('id')?.startsWith('eq.')){
     const pid=eq(u.searchParams,'id'),sid=u.searchParams.has('school_id')?eq(u.searchParams,'school_id'):null,author=u.searchParams.has('author_id')?eq(u.searchParams,'author_id'):null;
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where id=$1 and ($2::uuid is null or school_id=$2) and ($3::uuid is null or author_id=$3) and ($4::boolean is null or is_repost=$4) limit 1',[pid,sid,author,u.searchParams.get('is_repost')==='eq.false'?false:null]));
    }
    const sid=eq(u.searchParams,'school_id'),limit=Number(u.searchParams.get('limit')),offset=Number(u.searchParams.get('offset')||0);
    const author=u.searchParams.has('author_id')?eq(u.searchParams,'author_id'):null;
    if(!Number.isInteger(limit)||limit<1||limit>(author?21:20)||!Number.isInteger(offset)||offset<0||offset>10000)return send(400,{message:'Quota cap'});
    const exclude=u.searchParams.get('id')?.startsWith('neq.')?u.searchParams.get('id').slice(4):null;
    let time=null,key=null,term=null,tag=null;
    if(u.searchParams.has('or')){
     const m=/^\(created_at\.lt\.([^,]+),and\(created_at\.eq\.([^,]+),id\.lt\.([0-9a-f-]+)\)\)$/.exec(u.searchParams.get('or'));
     if(!m||m[1]!==m[2]||!uuid.test(m[3])||u.searchParams.get('created_at')!=='lte.'+m[1]||!Number.isFinite(Date.parse(m[1])))return send(400,{message:'Invalid feed cursor'});time=m[1];key=m[3];
    }
    const q=u.searchParams.get('body'),ht=u.searchParams.get('hashtags');
    let promotion=null;
    if(q){
     if(q.startsWith('like.[UMKM FAM]%')){promotion=q.slice(5);if(!/^\[UMKM FAM\]%(?:\nKategori: (?:Kuliner|Busana|Jasa|Kesehatan|Pendidikan|Lainnya)\nStatus: %)?$/.test(promotion))return send(400,{message:'Invalid promotion filter'});}
     else{if(!q.startsWith('ilike.%')||!q.endsWith('%')||q.length>108)return send(400,{message:'Invalid search'});term=q.slice(6);}
    }
    if(ht){const m=/^cs\.\{([\p{L}\p{N}_]{1,64})\}$/u.exec(ht);if(!m)return send(400,{message:'Invalid hashtag'});tag=m[1];}
    const args=[sid,limit,author,u.searchParams.get('is_repost')==='eq.false'?false:u.searchParams.get('is_repost')==='eq.true'?true:null,u.searchParams.get('photo_attached')==='eq.true'?true:null,exclude,offset,u.searchParams.get('created_at')?.startsWith('gte.')?u.searchParams.get('created_at').slice(4):null,u.searchParams.getAll('created_at').find(t=>t.startsWith('lte.'))?.slice(4)??null,time,key,term,tag,promotion];
    return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and ($3::uuid is null or author_id=$3) and ($4::boolean is null or is_repost=$4) and ($5::boolean is null or photo_attached=$5) and ($6::uuid is null or id<>$6) and ($8::timestamptz is null or created_at>=$8) and ($9::timestamptz is null or created_at<=$9) and ($10::timestamptz is null or created_at<$10 or (created_at=$10 and id<$11::uuid)) and ($12::text is null or body ilike $12) and ($13::text is null or hashtags @> array[$13::text]) and ($14::text is null or body like $14) order by created_at desc,id desc limit $2 offset $7',args));
   }
   if(route==='/rest/v1/post_likes'||route==='/rest/v1/post_bookmarks'){
    const table=route.endsWith('post_likes')?'post_likes':'post_bookmarks';
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>k!=='post_id'))return send(400,{message:'Unsupported fixture field'});
     await stage.asUser(x.id,'insert into public.'+table+'(post_id) values($1)',[body.post_id]);return send(201,[]);
    }
    if(req.method==='DELETE'){
     await stage.asUser(x.id,'delete from public.'+table+' where post_id=$1 and user_id=$2',[eq(u.searchParams,'post_id'),eq(u.searchParams,'user_id')]);return send(200,[]);
    }
    if(req.method==='GET'&&table==='post_bookmarks'){
     const uid=eq(u.searchParams,'user_id'),sid=eq(u.searchParams,'posts.school_id');
     const offset=Number(u.searchParams.get('offset')||0),limit=Number(u.searchParams.get('limit'));
     if(!Number.isInteger(offset)||offset<0||offset>10000||!Number.isInteger(limit)||limit<1||limit>21)return send(400,{message:'Invalid fixture bounds'});
     return send(200,await stage.asUser(x.id,"select b.post_id,b.created_at,jsonb_build_object('id',p.id,'author_id',p.author_id,'body',p.body,'created_at',p.created_at,'photo_attached',p.photo_attached,'is_public',p.is_public,'school_id',p.school_id,'is_repost',p.is_repost,'original_post_id',p.original_post_id,'poll_options',p.poll_options,'poll_closes_at',p.poll_closes_at,'view_count',p.view_count) as posts from public.post_bookmarks b join public.posts p on p.id=b.post_id where b.user_id=$1 and p.school_id=$2 order by b.created_at desc,b.post_id limit $3 offset $4",[uid,sid,limit,offset]));
    }
    return send(405,{message:'Not allowed'});
   }
   if(route==='/rest/v1/post_comments'){
    const columns=projection(u,commentColumns);
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['id','post_id','parent_id','body'].includes(k)))return send(400,{message:'Unsupported fixture field'});
     return respondRows(req,send,await stage.asUser(x.id,'insert into public.post_comments(id,post_id,parent_id,body) values($1,$2,$3,$4) returning '+columns,[body.id,body.post_id,body.parent_id,body.body]),201);
    }
    if(req.method==='PATCH'){
     if(Object.keys(body).join(',')!=='photo_attached'||body.photo_attached!==true)return send(400,{message:'Invalid attachment'});
     return respondRows(req,send,await stage.asUser(x.id,'update public.post_comments set photo_attached=true where id=$1 and photo_key=$2 returning '+columns,[eq(u.searchParams,'id'),eq(u.searchParams,'photo_key')]));
    }
    const pid=u.searchParams.has('post_id')?eq(u.searchParams,'post_id'):null;
    if(u.searchParams.has('id')){
     const author=u.searchParams.has('author_id')?eq(u.searchParams,'author_id'):null;
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.post_comments where ($1::uuid is null or post_id=$1) and id=$2 and ($3::uuid is null or author_id=$3)',[pid,eq(u.searchParams,'id'),author]));
    }
    const limit=Number(u.searchParams.get('limit'));if(!Number.isInteger(limit)||limit<1||limit>30)return send(400,{message:'Quota cap'});
    let time=null,key=null;
    if(u.searchParams.has('or')){
     const or=u.searchParams.get('or');
     const match=/^\(created_at\.lt\.([^,]+),and\(created_at\.eq\.([^,]+),id\.lt\.([0-9a-f-]+)\)\)$/.exec(or);
     if(!match||match[1]!==match[2]||!uuid.test(match[3])||u.searchParams.get('created_at')!=='lte.'+match[1]||!Number.isFinite(Date.parse(match[1])))return send(400,{message:'Invalid cursor'});
     time=match[1];key=match[3];
    }
    return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.post_comments where post_id=$1 and ($2::timestamptz is null or created_at<$2 or (created_at=$2 and id<$3::uuid)) order by created_at desc,id desc limit $4',[pid,time,key,limit]));
   }
   return send(404,{message:'Unknown fixture route'});
  }catch(e){
   const status=e.code==='23505'||e.code==='23503'?409:e.code==='42501'?403:e.code==='P0001'?429:e.code==='23514'||e.code==='22023'?400:503;
   if(status===503)console.error('Isolated fixture request failed',route,e.message);
   return send(status,{code:e.code||'fixture_unavailable',message:'Fixture request rejected'});
  }
 });
 await new Promise(resolve=>server.listen(port,'127.0.0.1',resolve));url='http://127.0.0.1:'+server.address().port;
 return {url,counts,stage,setProxyRedirect:value=>{redirectProxy=value;},setLinkMode:mode=>{linkMode=mode;},confirmation:email=>confirmations.get(email)?.code,pkce:email=>{const v=confirmations.get(email)?.pkce;return v?{code:v.code,flowId:v.flowId}:null;},expireConfirmation:email=>{const c=confirmations.get(email);if(c)c.expires=0;},invite:async email=>{
  if(!email.endsWith('@example.invalid')||newAccounts.has(email))throw Error('Invalid fixture invitation');
  const x={id:postId(nextAccount++),email,password:randomBytes(32).toString('hex'),confirmed:false};newAccounts.set(email,x);await stage.createAuth(x.id,x.email);return createConfirmation(x,'invite');
 },failPassword:email=>passwordFailures.add(email),activeSessions:email=>[...sessions.values()].filter(x=>x.email===email).length,revoke(email){for(const [token,x] of sessions)if(x.email===email)sessions.delete(token);},close:async()=>{await new Promise(resolve=>server.close(resolve));await stage.close();globalThis.fetch=originalFetch;globalThis.caches=originalCaches;}};
}
if(process.argv[1]?.endsWith('/fixture.mjs')){const f=await startFixture(Number(process.argv[2]||4311));console.log(f.url+' migrations='+f.stage.migrationCount);}
