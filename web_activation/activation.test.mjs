import test from 'node:test';
import assert from 'node:assert/strict';
import {readActivation, passwordValid, createActivationClient, nativeActivationIntent} from './activation.mjs';

const fakeToken = 'fake-test-token-only_' + 'a'.repeat(48);
const password = 'Synthetic-test-password!';
const activation = {token_hash:fakeToken,type:'invite'};
const json = (body, status=200) => new Response(JSON.stringify(body), {status});

test('accepts only explicit invite and recovery fragments; rejects duplicates and other types', () => {
  assert.deepEqual(readActivation('#type=invite&token_hash='+fakeToken), activation);
  assert.equal(readActivation('#type=recovery&token_hash='+fakeToken).type, 'recovery');
  assert.equal(readActivation('#type=signup&token_hash='+fakeToken), null);
  assert.equal(readActivation('#type=invite&type=recovery&token_hash='+fakeToken), null);
  assert.equal(readActivation('#type=invite&token_hash=short'), null);
  assert.equal(passwordValid('short','short'), false);
  assert.equal(passwordValid(password,'different'), false);
});

test('an explicit submit verifies and then updates only using the new verified session', async () => {
  const calls = [];
  const fetcher = async (url, opts) => { calls.push({url,opts}); return url.endsWith('/verify') ? json({access_token:'test-session'}) : json({}); };
  const client = createActivationClient(fetcher);
  assert.equal(calls.length,0);
  await client.activate(activation,password,password);
  assert.equal(calls.length,3);
  assert.ok(calls[0].url.endsWith('/verify'));
  assert.deepEqual(JSON.parse(calls[0].opts.body),activation);
  assert.equal(calls[0].opts.headers.Authorization,undefined);
  assert.ok(calls[1].url.endsWith('/user'));
  assert.equal(calls[1].opts.headers.Authorization,'Bearer test-session');
  assert.deepEqual(JSON.parse(calls[1].opts.body),{password});
  assert.ok(calls[2].url.endsWith('/logout?scope=local'));
  assert.equal(calls[1].opts.credentials,'omit');
  assert.equal(calls[1].opts.referrerPolicy,'no-referrer');
});

test('invalid link and invalid password cannot call password update', async () => {
  let calls=0;
  const client=createActivationClient(async()=>{calls++;return json({error:'invalid'},400);});
  await assert.rejects(client.activate(activation,'short','short'));
  assert.equal(calls,0);
  await assert.rejects(client.activate(activation,password,password));
  assert.equal(calls,1);
});

test('when update fails, retry uses only the same verified session without consuming token twice', async () => {
  const calls=[];
  const client=createActivationClient(async(url,opts)=>{
    calls.push({url,opts});
    if(url.endsWith('/verify'))return json({access_token:'test-session'});
    if(calls.length===2)return json({},500);
    return json({});
  });
  await assert.rejects(client.activate(activation,password,password));
  await client.activate(activation,password,password);
  assert.equal(calls.filter(c=>c.url.endsWith('/verify')).length,1);
  assert.equal(calls.filter(c=>c.url.endsWith('/user')).length,2);
});

test('recovery sends email only to Supabase, with fixed redirect', async () => {
  let request;
  const client=createActivationClient(async(url,opts)=>{request={url,opts};return json({});});
  await client.requestRecovery('synthetic@example.invalid');
  assert.equal(new URL(request.url).searchParams.get('redirect_to'),'https://famedia.web.id/');
  assert.deepEqual(JSON.parse(request.opts.body),{email:'synthetic@example.invalid'});
});

test('Android browser can retry a native PKCE callback without leaking the code to its fallback', () => {
  const code = 'synthetic-pkce-code-12345678';
  const intent = nativeActivationIntent('?code='+code, '', 'Android');
  assert.equal(intent, 'intent://famedia.web.id/aktivasi/?code='+code+
    '#Intent;scheme=https;package=id.alumniconnect.alumni_connect;S.browser_fallback_url='+
    encodeURIComponent('https://famedia.web.id/aktivasi/')+';end');
  assert.equal(nativeActivationIntent('?code='+code, '', 'Desktop'), null);
  for (const search of ['?code=short', '?code='+code+'&code='+code, '?code='+code+'&next=evil',
    '?code='+code+'%3Bpackage%3Devil', '?access_token='+code]) {
    assert.equal(nativeActivationIntent(search, '', 'Android'), null);
  }
  assert.equal(nativeActivationIntent('?code='+code, '#type=recovery', 'Android'), null);
});

test('fallback page offers a manual app button and strips the URL before any tap', async () => {
  const elements = new Map();
  const element = id => {
    if (!elements.has(id)) elements.set(id, {hidden:true, dataset:{}, value:'',
      addEventListener(event, callback) { this[event] = callback; }});
    return elements.get(id);
  };
  const code = 'synthetic-pkce-code-12345678';
  const calls = [];
  const listeners = {};
  const saved = new Map();
  for (const [key,value] of Object.entries({
    document:{getElementById:element},
    navigator:{userAgent:'Android'},
    location:{hash:'', search:'?code='+code, pathname:'/aktivasi/', assign:url=>calls.push(['open',url])},
    history:{replaceState:(_state,_title,path)=>calls.push(['history',path])},
    addEventListener:(name,callback)=>listeners[name]=callback,
  })) {
    saved.set(key,Object.getOwnPropertyDescriptor(globalThis,key));
    Object.defineProperty(globalThis,key,{value, configurable:true, writable:true});
  }
  try {
    await import('./activation.mjs?fallback-page-test');
    assert.deepEqual(calls,[['history','/aktivasi/']]);
    assert.equal(element('open-native').hidden,false);
    element('open-native').click();
    assert.deepEqual(calls[1],['open',nativeActivationIntent('?code='+code,'','Android')]);
    listeners.pagehide();
    assert.equal(element('open-native').hidden,true);
    element('open-native').click();
    assert.equal(calls.length,2);
  } finally {
    for (const [key,descriptor] of saved) {
      if (descriptor) Object.defineProperty(globalThis,key,descriptor);
      else delete globalThis[key];
    }
  }
});
