import test from 'node:test';
import assert from 'node:assert/strict';
import {readActivation, passwordValid, createActivationClient} from './activation.mjs';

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
