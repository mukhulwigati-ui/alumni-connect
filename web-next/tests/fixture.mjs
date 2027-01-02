import {createServer} from 'node:http';
import {randomBytes,createHmac} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {handleMedia} from '../../cloudflare/media.mjs';
import {startStageDb,school,identities,postId} from './stage-db.mjs';

const password='synthetic-only';
const b64=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
function user(x){return {id:x.id,email:x.email,aud:'authenticated',role:'authenticated',app_metadata:{},user_metadata:{},created_at:'2000-01-01T00:00:00Z'};}
export async function startFixture(port=0) {
 const stage=await startStageDb();
 const secret=randomBytes(32), sessions=new Map(), counts={};
 const media=new Map();
 // Real image files are synthetic, held privately in a fake R2 binding.
 for(const [idx,x] of identities.entries()){
  if(x.status!=='approved'||x.readerOnly)continue;
  for(const [i,name] of [[0,'portrait'],[2,'landscape'],[3,'square']]){
   media.set('posts/'+postId((idx+1)*100+i)+'/photo',await readFile(new URL('./media/'+name+'.webp',import.meta.url)));
  }
 }
 let url='';
 const bucket={get:async(key)=>{
  counts['bucket.get']=(counts['bucket.get']||0)+1;
  const bytes=media.get(key);return bytes?{body:new Uint8Array(bytes),size:bytes.length,httpMetadata:{contentType:'image/webp'}}:null;
 }};
 function token(x){
  const header=b64({alg:'HS256',typ:'JWT'}), payload=b64({sub:x.id,email:x.email,role:'authenticated',aud:'authenticated',jti:randomBytes(16).toString('hex'),exp:Math.floor(Date.now()/1000)+3600,iat:Math.floor(Date.now()/1000)});
  const body=header+'.'+payload; const value=body+'.'+createHmac('sha256',secret).update(body).digest('base64url');
  sessions.set(value,x);return value;
 }
 // Deliberately small REST contract. Projection identifiers are selected from
 // fixed allowlists; all values, filters and writes are bound SQL parameters.
 const postColumns=['id','author_id','body','created_at','photo_attached','is_public','is_repost','school_id','web_submission_id'];
 const commentColumns=['id','post_id','parent_id','author_id','body','created_at','photo_attached'];
 const projection=(u,allowed)=>{const list=(u.searchParams.get('select')||'id').split(',');if(list.some(v=>!allowed.includes(v)))throw Error('Invalid projection');return list.join(',');};
 const respondRows=(req,send,rows,status=200)=>send(status,(req.headers.accept||'').includes('application/vnd.pgrst.object+json')?rows[0]??null:rows);
 const eq=(p,key)=>{const v=p.get(key);if(!v?.startsWith('eq.')||!uuid.test(v.slice(3)))throw Error('Invalid fixture filter');return v.slice(3)};
 const server=createServer(async(req,res)=>{
  const u=new URL(req.url,'http://localhost'), route=u.pathname;
  counts[route]=(counts[route]||0)+1;
  const send=(status,body)=>{res.writeHead(status,{'content-type':'application/json','cache-control':'no-store'});res.end(JSON.stringify(body));};
  try {
   let body={};if(req.method==='POST'){try{let raw='';for await(const chunk of req){if(raw.length>65536)throw Error('large');raw+=chunk;}body=JSON.parse(raw||'{}');}catch{return send(400,{message:'bad fixture request'});}}
   if(route.startsWith('/media/photos/')&&req.method==='GET'){
    const response=await handleMedia(new Request(url+route,{headers:{authorization:req.headers.authorization||''}}),{
     MEDIA_BUCKET:bucket,SUPABASE_URL:url,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_fixture_test',MEDIA_QUOTA_SECRET:stage.quotaSecret,MEDIA_QUOTA_MODE:'normal'
    });
    res.writeHead(response.status,Object.fromEntries(response.headers));return res.end(Buffer.from(await response.arrayBuffer()));
   }
   if(route==='/auth/v1/token'&&u.searchParams.get('grant_type')==='password') {
    const x=identities.find(x=>x.email===body.email);
    if(!x||body.password!==password) return send(400,{error:'invalid_grant',message:'Invalid login credentials'});
    return send(200,{access_token:token(x),refresh_token:randomBytes(24).toString('hex'),expires_in:3600,token_type:'bearer',user:user(x)});
   }
   const auth=(req.headers.authorization||'').replace(/^Bearer /,'');
   const x=sessions.get(auth);
   if(!x) return send(401,{message:'Unauthorized'});
   if(route==='/auth/v1/user')return send(200,user(x));
   if(route==='/auth/v1/logout'){sessions.delete(auth);return send(200,{});}
   if(route==='/rest/v1/rpc/fam_quota_mode')return send(200,(await stage.asUser(x.id,'select public.fam_quota_mode() as value'))[0].value);
   if(route==='/rest/v1/rpc/fam_media_quota_mode')return send(200,(await stage.asUser(x.id,'select public.fam_media_quota_mode(false) as value'))[0].value);
   if(route==='/rest/v1/rpc/fam_terms_receipt'){
    const rows=await stage.asUser(x.id,'select public.fam_terms_receipt($1::uuid,$2::text,$3::boolean) as value',[body.sid,body.version_id,body.accept_now]);
    return send(200,rows[0].value);
   }
   if(route==='/rest/v1/rpc/fam_post_metrics'){
    if(!Array.isArray(body.ids)||body.ids.length>30||body.ids.some(id=>!uuid.test(id)))return send(400,{message:'Invalid metric IDs'});
    return send(200,await stage.asUser(x.id,'select * from public.fam_post_metrics($1::uuid[])',[body.ids]));
   }
   if(route==='/rest/v1/rpc/fam_reserve_r2'){
    const rows=await stage.asUser(x.id,'select public.fam_reserve_r2($1::integer,$2::bigint,$3::text) as value',[body.bytes,body.sent_at,body.signature]);
    return send(200,rows[0].value);
   }
   if(route==='/rest/v1/memberships'){
    const sid=eq(u.searchParams,'school_id');
    if(u.searchParams.get('user_id')?.startsWith('eq.')){
     const rows=await stage.asUser(x.id,'select display_name,status from public.memberships where school_id=$1 and user_id=$2',[sid,eq(u.searchParams,'user_id')]);
     return send(200,rows);
    }
    const filter=u.searchParams.get('user_id')||'';
    const ids=filter.startsWith('in.(')&&filter.endsWith(')')?filter.slice(4,-1).split(','):[];
    if(ids.length>31||!ids.length||ids.some(v=>!uuid.test(v)))return send(400,{message:'Invalid fixture filter'});
    return send(200,await stage.asUser(x.id,"select user_id,display_name from public.memberships where school_id=$1 and status='approved' and user_id=any($2::uuid[])",[sid,ids]));
   }
   if(route==='/rest/v1/posts'){
    const columns=projection(u,postColumns);
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['school_id','body','is_public','web_submission_id'].includes(k)))return send(400,{message:'Unsupported fixture field'});
     const rows=await stage.asUser(x.id,'insert into public.posts(school_id,body,is_public,web_submission_id) values($1,$2,$3,$4) returning '+columns,[body.school_id,body.body,body.is_public??false,body.web_submission_id??null]);
     return respondRows(req,send,rows,201);
    }
    if(u.searchParams.has('web_submission_id')){
     const rows=await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 and author_id=$2 and web_submission_id=$3',[eq(u.searchParams,'school_id'),eq(u.searchParams,'author_id'),eq(u.searchParams,'web_submission_id')]);
     return respondRows(req,send,rows);
    }
    if(u.searchParams.has('id')){
     const pid=eq(u.searchParams,'id'),sid=u.searchParams.has('school_id')?eq(u.searchParams,'school_id'):null;
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where id=$1 and ($2::uuid is null or school_id=$2) limit 1',[pid,sid]));
    }
    const sid=eq(u.searchParams,'school_id'),limit=Number(u.searchParams.get('limit'));
    if(!Number.isInteger(limit)||limit<1||limit>20)return send(400,{message:'Quota cap'});
    return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.posts where school_id=$1 order by created_at desc,id desc limit $2',[sid,limit]));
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
    return send(405,{message:'Not allowed'});
   }
   if(route==='/rest/v1/post_comments'){
    const columns=projection(u,commentColumns);
    if(req.method==='POST'){
     if(Object.keys(body).some(k=>!['id','post_id','parent_id','body'].includes(k)))return send(400,{message:'Unsupported fixture field'});
     return respondRows(req,send,await stage.asUser(x.id,'insert into public.post_comments(id,post_id,parent_id,body) values($1,$2,$3,$4) returning '+columns,[body.id,body.post_id,body.parent_id,body.body]),201);
    }
    const pid=eq(u.searchParams,'post_id');
    if(u.searchParams.has('id')){
     const author=u.searchParams.has('author_id')?eq(u.searchParams,'author_id'):null;
     return respondRows(req,send,await stage.asUser(x.id,'select '+columns+' from public.post_comments where post_id=$1 and id=$2 and ($3::uuid is null or author_id=$3)',[pid,eq(u.searchParams,'id'),author]));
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
 return {url,counts,stage,revoke(email){for(const [token,x] of sessions)if(x.email===email)sessions.delete(token);},close:async()=>{await new Promise(resolve=>server.close(resolve));await stage.close();}};
}
if(process.argv[1]?.endsWith('/fixture.mjs')){const f=await startFixture(Number(process.argv[2]||4311));console.log(f.url+' migrations='+f.stage.migrationCount);}
