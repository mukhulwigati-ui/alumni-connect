import {createServer} from 'node:http';
import {randomBytes,createHmac} from 'node:crypto';
const school='00000000-0000-4000-8000-000000000010';
const identities=[
 {id:'00000000-0000-4000-8000-000000000011',email:'approved@example.invalid',name:'Amin (uji)',status:'approved'},
 {id:'00000000-0000-4000-8000-000000000012',email:'second@example.invalid',name:'Salim (uji)',status:'approved'},
 {id:'00000000-0000-4000-8000-000000000013',email:'pending@example.invalid',name:'Hasan (uji)',status:'pending'}
];
const password='synthetic-only';
const secret=randomBytes(32);
const sessions=new Map();
const counts={};
const b64=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
function user(x){return {id:x.id,email:x.email,aud:'authenticated',role:'authenticated',app_metadata:{},user_metadata:{},created_at:'2000-01-01T00:00:00Z'};}
function token(x){
 const header=b64({alg:'HS256',typ:'JWT'}), payload=b64({sub:x.id,email:x.email,role:'authenticated',aud:'authenticated',exp:Math.floor(Date.now()/1000)+3600,iat:Math.floor(Date.now()/1000)});
 const body=header+'.'+payload; const value=body+'.'+createHmac('sha256',secret).update(body).digest('base64url');
 sessions.set(value,x);return value;
}
export async function startFixture(port=0) {
 const server=createServer(async(req,res)=>{
  const u=new URL(req.url,'http://localhost');
  const route=u.pathname;
  counts[route]=(counts[route]||0)+1;
  const send=(status,body)=>{res.writeHead(status,{'content-type':'application/json','cache-control':'no-store'});res.end(JSON.stringify(body));};
  let body={};if(req.method==='POST'){try{let raw='';for await(const chunk of req)raw+=chunk;body=JSON.parse(raw||'{}');}catch{return send(400,{message:'bad fixture request'});}}
  if(route==='/auth/v1/token'&&u.searchParams.get('grant_type')==='password') {
   const x=identities.find(x=>x.email===body.email);
   if(!x||body.password!==password) return send(400,{error:'invalid_grant',message:'Invalid login credentials'});
   return send(200,{access_token:token(x), refresh_token:randomBytes(24).toString('hex'),expires_in:3600,token_type:'bearer',user:user(x)});
  }
  const x=sessions.get((req.headers.authorization||'').replace(/^Bearer /,''));
  if(!x) return send(401,{message:'Unauthorized'});
  if(route==='/auth/v1/user')return send(200,user(x));
  if(route==='/auth/v1/logout'){sessions.delete((req.headers.authorization||'').replace(/^Bearer /,''));return send(200,{});}
  if(route==='/rest/v1/rpc/fam_quota_mode')return send(200,0);
  if(route==='/rest/v1/memberships'){
   if(u.searchParams.get('school_id')!=='eq.'+school)return send(403,{message:'Wrong school'});
   if(u.searchParams.get('user_id')==='eq.'+x.id)return send(200,{display_name:x.name,status:x.status}); 
   if(x.status!=='approved')return send(403,{message:'Not approved'});
   return send(200,identities.filter(i=>i.status==='approved').map(i=>({user_id:i.id,display_name:i.name})));
  }
  if(route==='/rest/v1/posts'){
   if(x.status!=='approved'||u.searchParams.get('school_id')!=='eq.'+school)return send(403,{message:'Not approved'});
   if(Number(u.searchParams.get('limit'))>20)return send(400,{message:'Quota cap'});
   return send(200,Array.from({length:20},(_,i)=>({id:'00000000-0000-4000-8000-'+String(100+i).padStart(12,'0'),author_id:x.id,body:(i===0?'Data khusus pengujian '+x.name:'Postingan sintetis '+(i+1)),created_at:'2027-01-01T00:00:00Z',photo_attached:false})));
  }
  return send(404,{message:'Unknown fixture route'});
 });
 await new Promise(resolve=>server.listen(port,'127.0.0.1',resolve));
 return {url:'http://127.0.0.1:'+server.address().port,counts,close:()=>new Promise(resolve=>server.close(resolve))};
}
if(process.argv[1]?.endsWith('/fixture.mjs')){const f=await startFixture(Number(process.argv[2]||4311));console.log(f.url);}
