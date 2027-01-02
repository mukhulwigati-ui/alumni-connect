// Existing Flutter official link contract. This pure helper is not invoked
// automatically by the loopback candidate; native device/host verification
// and production cutover authorization are required before enabling it.
export const nativePackage='id.alumniconnect.alumni_connect';
export const officialFallback='https://famedia.web.id/?app=web';
export function nativeLoginIntent(location:URL,userAgent:string,hasLinkedContent:boolean){
 if(location.origin!=='https://famedia.web.id'||location.username||location.password||!['/','/feed'].includes(location.pathname)||location.hash||[...location.searchParams.keys()].some(k=>k!=='app')||!userAgent.includes('Android')||hasLinkedContent||location.searchParams.has('post')||location.searchParams.has('status')||location.searchParams.getAll('app').includes('web'))return null;
 return 'intent://famedia.web.id/buka-aplikasi/#Intent;scheme=https;package='+nativePackage+';S.browser_fallback_url='+encodeURIComponent(officialFallback)+';end';
}
// For the legacy Android-only /aktivasi/ callback, keep the existing
// strict query-only one-time code. Never hand off a normal web session,
// fragment or newer web-only multi-flow verifier; the callback is native.
export function nativeActivationIntent(location:URL,userAgent:string){
 if(location.origin!=='https://famedia.web.id'||location.username||location.password||!userAgent.includes('Android')||!['/aktivasi','/aktivasi/'].includes(location.pathname)||location.hash||location.searchParams.size!==1)return null;
 const code=location.searchParams.get('code');
 if(!code||!/^[A-Za-z0-9_-]{16,256}$/.test(code))return null;
 return 'intent://famedia.web.id/aktivasi/?code='+code+'#Intent;scheme=https;package='+nativePackage+';S.browser_fallback_url='+encodeURIComponent('https://famedia.web.id/aktivasi/')+';end';
}
