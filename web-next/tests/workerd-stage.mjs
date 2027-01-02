// Isolated Cloudflare runtime test. Never use remote resource bindings.
import {Miniflare,Log,LogLevel} from 'miniflare';
import {startFixture} from './fixture.mjs';
import {readFile,readdir} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {createServer} from 'node:http';
const root=new URL('../.cloudflare/output/v1/workers/default/',import.meta.url);
const config=JSON.parse(await readFile(new URL('worker.config.json',root),'utf8'));
if(config.env?.ASSETS?.type!=='assets'||Object.keys(config.env).length!==1)throw Error('Unexpected worker resource binding');
const nativeFetch=globalThis.fetch, fixture=await startFixture(4311);
let mf,statsServer;
// Seed only a synthetic nonempty inbox using the real native RPC.
await fixture.stage.asUser('00000000-0000-4000-8000-000000000011',"select public.fam_terms_receipt($1::uuid,'2026-12-26',true)",['7612b62c-9db4-46a8-8fb2-77be080e25d1']);
await fixture.stage.asUser('00000000-0000-4000-8000-000000000011',"select public.fam_dm_send($1::uuid,$2::uuid,$3::text)",['7612b62c-9db4-46a8-8fb2-77be080e25d1','00000000-0000-4000-8000-000000000015','Pesan benchmark sintetis']);
const statistics={calls:0,requestBytes:0,responseBytes:0,denied:0,paths:{}};
try{
 const bundle=new URL('bundle/',root);
 const modules={};
 for(const path of await readdir(bundle,{recursive:true})){
  if(!/\.(js|json|css)$/.test(path))continue;
  modules[path]={type:path.endsWith('.js')?'esm':path.endsWith('.json')?'json':'text',contents:await readFile(new URL(path,bundle),'utf8')};
 }
 // Measurement marker at the actual user-worker entry; bypassed static assets lack it.
 modules['__stage_entry.js']={type:'esm',contents:"import app from './index.js'; export default {async fetch(req,env,ctx){const res=await app.fetch(req,env,ctx);const h=new Headers(res.headers);h.set('x-fam-stage-worker','1');return new Response(res.body,{status:res.status,statusText:res.statusText,headers:h});}}"};
 mf=new Miniflare({
  host:'127.0.0.1',port:4312,cf:false,log:new Log(LogLevel.WARN),workers:[{
   config:{name:'famedia-isolated-test',compatibilityDate:config.compatibilityDate,compatibilityFlags:config.compatibilityFlags,
    manifest:{mainModule:'__stage_entry.js',modulesRoot:fileURLToPath(bundle),modules},
    assets:{directory:fileURLToPath(new URL('assets/',root)),hasUserWorker:true},
    env:{ASSETS:{type:'assets'},FAM_PREVIEW_SUPABASE_URL:{type:'text',value:fixture.url},FAM_PREVIEW_SUPABASE_KEY:{type:'text',value:'sb_publishable_fixture_test'}}
   },
   dev:{outboundService:{type:'fetcher',handler:async request=>{
   const dest=new URL(request.url);
   if(dest.origin!==fixture.url){statistics.denied++;return new Response(null,{status:403});}
   const body=request.method==='GET'||request.method==='HEAD'?undefined:await request.arrayBuffer();
   if(body&&body.byteLength>3*1024*1024)return new Response(null,{status:413});
   statistics.calls++;statistics.requestBytes+=body?.byteLength||0;
   const key=dest.pathname;statistics.paths[key]=(statistics.paths[key]||0)+1;
   const headers=new Headers(request.headers);
   headers.delete('host');headers.delete('content-length');
   const res=await nativeFetch(dest,{method:request.method,headers,body,redirect:'manual'});
   const buffer=await res.arrayBuffer();statistics.responseBytes+=buffer.byteLength;
   const out=new Headers(res.headers);out.delete('content-encoding');if(out.has('content-length')&&request.method!=='HEAD')out.set('content-length',String(buffer.byteLength));
   return new Response(request.method==='HEAD'||[204,304].includes(res.status)?null:buffer,{status:res.status,headers:out});
  }
 }}} ]});
 await mf.ready;
 statsServer=createServer((req,res)=>{
  if(req.url!=='/metrics'||req.method!=='GET'){res.writeHead(404);res.end();return;}
  res.writeHead(200,{'content-type':'application/json','cache-control':'no-store'});res.end(JSON.stringify({outbound:statistics,fixture:fixture.counts}));
 });
 await new Promise(resolve=>statsServer.listen(4313,'127.0.0.1',resolve));
 console.log('Workerd local fixture ready at '+await mf.ready);
 await new Promise(resolve=>{process.once('SIGTERM',resolve);process.once('SIGINT',resolve);});
}finally{
 if(statsServer)await new Promise(resolve=>statsServer.close(resolve));
 await mf?.dispose();await fixture.close();
}
