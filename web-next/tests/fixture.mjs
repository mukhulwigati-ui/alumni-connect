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
    if(ids.length>20||!ids.length||ids.some(v=>!uuid.test(v)))return send(400,{message:'Invalid fixture filter'});
    return send(200,await stage.asUser(x.id,"select user_id,display_name from public.memberships where school_id=$1 and status='approved' and user_id=any($2::uuid[])",[sid,ids]));
   }
   if(route==='/rest/v1/posts'){
    if(u.searchParams.has('id')){
     return send(200,await stage.asUser(x.id,'select id,author_id,is_repost,photo_attached from public.posts where id=$1 limit 1',[eq(u.searchParams,'id')]));
    }
    const sid=eq(u.searchParams,'school_id'),limit=Number(u.searchParams.get('limit'));
    if(!Number.isInteger(limit)||limit<1||limit>20)return send(400,{message:'Quota cap'});
    return send(200,await stage.asUser(x.id,'select id,author_id,body,created_at,photo_attached from public.posts where school_id=$1 order by created_at desc,id desc limit $2',[sid,limit]));
   }
   return send(404,{message:'Unknown fixture route'});
  }catch(e){console.error('Isolated fixture request failed',route,e.message);return send(503,{message:'Fixture unavailable'});}
 });
 await new Promise(resolve=>server.listen(port,'127.0.0.1',resolve));url='http://127.0.0.1:'+server.address().port;
 return {url,counts,stage,revoke(email){for(const [token,x] of sessions)if(x.email===email)sessions.delete(token);},close:async()=>{await new Promise(resolve=>server.close(resolve));await stage.close();}};
}
if(process.argv[1]?.endsWith('/fixture.mjs')){const f=await startFixture(Number(process.argv[2]||4311));console.log(f.url+' migrations='+f.stage.migrationCount);}
