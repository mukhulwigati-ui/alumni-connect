const encoder = new TextEncoder();
const b64 = bytes => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const encode = value => b64(encoder.encode(JSON.stringify(value)));
let cached;
async function accessToken(env) {
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT ?? env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (account.project_id !== 'alumni-connect-df5bf') throw new Error('Invalid Firebase project');
  const now = Math.floor(Date.now()/1000);
  if (cached?.email === account.client_email && cached.exp > now + 60) return cached.token;
  const key = await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(account.private_key.replace(/-----[^-]+-----|\s/g, '')), c => c.charCodeAt(0)), {name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'}, false, ['sign']);
  const assertion = encode({alg:'RS256',typ:'JWT'})+'.'+encode({iss:account.client_email,scope:'https://www.googleapis.com/auth/firebase.messaging',aud:'https://oauth2.googleapis.com/token',iat:now,exp:now+3600});
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5',key,encoder.encode(assertion));
  const response = await fetch('https://oauth2.googleapis.com/token',{method:'POST',body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion:assertion+'.'+b64(new Uint8Array(signature))})});
  if (!response.ok) throw new Error('Firebase OAuth failed');
  const data = await response.json();
  cached = {email:account.client_email,token:data.access_token,exp:now+Number(data.expires_in)};
  return cached.token;
}
export const pushMessage = token => ({
  token,
  notification: {title: 'ALUMNI CONNECT', body: 'Ada notifikasi baru untuk Anda.'},
  android: {priority: 'HIGH', notification: {sound: 'default', visibility: 'PRIVATE', channel_id: 'fam_activity'}},
});

// Internal server-side function only. Never expose device tokens or arbitrary sends to clients.
export async function sendPush(env, token) {
  const access = await accessToken(env);
  const response = await fetch('https://fcm.googleapis.com/v1/projects/alumni-connect-df5bf/messages:send',{
    method:'POST',headers:{Authorization:'Bearer '+access,'Content-Type':'application/json'},
    body:JSON.stringify({message: pushMessage(token)})
  });
  if (response.ok) return {sent:true};
  const data = await response.json().catch(()=>({}));
  const unregistered = data.error?.details?.some(d=>d.errorCode==='UNREGISTERED') ?? false;
  return {sent:false,unregistered,status:response.status};
}
