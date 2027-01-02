import test from 'node:test';
import assert from 'node:assert/strict';
import {nativeLoginIntent,nativeActivationIntent,officialFallback} from '../src/lib/client/native-handoff.ts';
test('official native login contract only opens the installed app on opted-in Android; no token or linked content transferred',()=>{
 const ua='Mozilla/5.0 (Linux; Android 14)';
 const intent=nativeLoginIntent(new URL('https://famedia.web.id/'),ua,false);
 assert.equal(intent,'intent://famedia.web.id/buka-aplikasi/#Intent;scheme=https;package=id.alumniconnect.alumni_connect;S.browser_fallback_url='+encodeURIComponent(officialFallback)+';end');
 for(const u of ['http://famedia.web.id/','https://www.famedia.web.id/','https://evil.example.invalid/','http://127.0.0.1:4312/','https://famedia.web.id/?app=web','https://famedia.web.id/?app=other&app=web','https://famedia.web.id/?post=123','https://famedia.web.id/?status=123','https://famedia.web.id/aktivasi/?code=abc','https://famedia.web.id/#access_token=secret','https://famedia.web.id/?refresh_token=secret'])assert.equal(nativeLoginIntent(new URL(u),ua,false),null);
 assert.equal(nativeLoginIntent(new URL('https://famedia.web.id/'),ua,true),null);
 assert.equal(nativeLoginIntent(new URL('https://famedia.web.id/'),'iPhone',false),null);
});
test('legacy activation intent matches existing native fixed package and credential-free fallback',()=>{
 const ua='Android',code='A'.repeat(32),base='https://famedia.web.id/aktivasi/';
 assert.equal(nativeActivationIntent(new URL(base+'?code='+code),ua),'intent://famedia.web.id/aktivasi/?code='+code+'#Intent;scheme=https;package=id.alumniconnect.alumni_connect;S.browser_fallback_url='+encodeURIComponent(base)+';end');
 for(const s of ['?code='+code+'&code='+code,'?code='+code+'&sb_flow_id=abcdefgh','?code='+code+'#access_token=x','#token_hash='+code+'&type=recovery','?code=bad','?code='+code+'&redirect=https://evil.example.invalid'])assert.equal(nativeActivationIntent(new URL(base+s),ua),null);
 assert.equal(nativeActivationIntent(new URL('https://evil.example.invalid/aktivasi/?code='+code),ua),null);
});
