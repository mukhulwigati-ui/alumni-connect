from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
 page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
 calls=[];page.on('request',lambda r:calls.append(r.url) if '/api/link-preview/' in r.url else None)
 page.goto(origin+'/');page.locator('[name=email]').fill('approved@example.invalid');page.locator('[name=password]').fill('synthetic-only')
 page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed')
 page.locator('#post-text').fill('Radio browser sintetis https://radio-public.example.org/news')
 page.locator('#audience').select_option('public');page.locator('[name=publicConsent]').check()
 page.get_by_role('button',name='Posting (uji)').click()
 page.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=False).wait_for()
 page.locator('[name=terms]').check();page.locator('[name=publicConsent]').check();page.get_by_role('button',name='Posting (uji)').click()
 post=page.locator('article.post').filter(has_text='Radio browser sintetis');post.wait_for()
 assert not calls,calls
 assert post.get_by_role('link',name='https://radio-public.example.org/news').get_attribute('rel')=='noopener noreferrer'
 post.get_by_role('button',name='Tampilkan pratinjau tautan').click()
 card=post.locator('.link-card');card.wait_for();assert 'Radio & kajian sintetis' in card.inner_text()
 img=card.locator('img');img.evaluate('(x)=>x.decode()');assert img.evaluate('(x)=>[x.naturalWidth,x.naturalHeight]')==[1,1]
 assert len(calls)==1,calls
 # Public revocation: hard reload after owner's actual visibility action
 # removes the affordance (not just cached card).
 post.get_by_role('link',name='Opsi',exact=True).click();page.wait_for_url('**/app/post/*#post-options')
 page.get_by_text('Ubah audiens',exact=True).click();page.get_by_role('button',name='Jadikan khusus FAM').click()
 page.get_by_text('Khusus FAM',exact=True).wait_for()
 assert page.get_by_role('button',name='Tampilkan pratinjau tautan').count()==0
 assert not errors,errors
 print('Actual Chromium: safe clickable post link, no eager request, explicit card with decoded image, removal after public-to-private change, no JS errors.')
 b.close()
