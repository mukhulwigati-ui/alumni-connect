import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {linkedText,publicPreviewTarget,likelyCard} from '../src/lib/linked-text.ts';
import {validRaster} from '../src/lib/server/raster.ts';
import {publicLinkInBody} from '../../cloudflare/public-sharing.mjs';
import {validPhoto} from '../../cloudflare/media.mjs';
test('linked text is literal, click-only HTTP(S) and mention style; no executable HTML or credentials',()=>{
 const body='Halo @amin_baru, <script>alert(1)</script> https://example.org/path. www.example.org, https://name:password@example.org/x javascript:alert(1)';
 const parts=linkedText(body);assert.equal(parts.map(x=>x.text).join(''),body);
 assert.deepEqual(parts.filter(x=>x.kind==='link').map(x=>x.href),['https://example.org/path','https://www.example.org/']);
 assert.equal(parts.filter(x=>x.kind==='mention')[0].text,'@amin_baru');
});
test('typed link preview guard matches existing Worker URL policy and refuses mixed YouTube cards',()=>{
 for(const url of ['https://radio-public.example.org/news','https://radio-public.example.org','http://example.org','https://127.0.0.1/','https://supabase.co/auth','https://radio-public.example.org/reset?token=secret','https://user:pass@radio-public.example.org/news','https://radio-public.example.org/%61uth','https://radio-public.example.org/news?secret=yes','https://radio-public.example.org#hash','https://example.org/'+ 'x'.repeat(64),'https://local.internal/','https://radio-public.example.org/news.','https://bad.invalid https://radio-public.example.org/news']){
  assert.equal(publicPreviewTarget(url)?.href,publicLinkInBody(url)?.href,url);
 }
 assert.equal(likelyCard('https://youtu.be/abcdefghijk https://radio-public.example.org/news'),false);
});
test('typed raster validator matches real Worker for synthetic valid and corrupted images',async()=>{
 const webp=new Uint8Array(await readFile(new URL('./media/square.webp',import.meta.url)));
 const png=new Uint8Array(Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==','base64'));
 const bad=new Uint8Array(Buffer.from('<svg onload=alert(1)>'));
 for(const bytes of [webp,png,bad,webp.slice(0,25),png.slice(0,25)])for(const mime of ['image/webp','image/png','image/jpeg','image/svg+xml'])assert.equal(validRaster(bytes,mime),validPhoto(bytes,mime));
 assert.equal(validRaster(webp,'image/webp'),true);assert.equal(validRaster(png,'image/png'),true);
});
