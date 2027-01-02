from playwright.sync_api import sync_playwright
from urllib.parse import urlparse
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
 external=[]
 def isolate(route):
  url=route.request.url
  if urlparse(url).netloc==urlparse(origin).netloc:
   route.continue_()
  elif url=='https://www.youtube-nocookie.com/embed/Abcdef123_-?autoplay=0&playsinline=1':
   external.append(url)
   route.fulfill(status=200,content_type='text/html',body='<html><body>Fixture player; no real video content.</body></html>')
  else:
   external.append('UNEXPECTED external '+url)
   route.abort()
 ctx.route('**/*',isolate)
 errors=[]
 page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
 def sign_in(email,pwd):
  page.goto(origin+'/');page.locator('[name=email]').fill(email);page.locator('[name=password]').fill(pwd)
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed')
 sign_in('approved@example.invalid','synthetic-only')
 body='Video browser sintetis https://www.youtube.com/watch?v=Abcdef123_-&autoplay=1'
 page.locator('#post-text').fill(body)
 page.get_by_role('button',name='Posting (uji)').click()
 terms=page.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=False)
 post=page.locator('article.post').filter(has_text='Video browser sintetis')
 terms.or_(post).first.wait_for()
 if terms.count():
  page.locator('[name=terms]').check()
  page.get_by_role('button',name='Posting (uji)').click()
 post.wait_for()
 assert post.locator('iframe').count()==0 and not external,external
 post.get_by_role('button',name='Tampilkan video YouTube').click()
 frame=post.locator('iframe');frame.wait_for()
 assert frame.get_attribute('src')=='https://www.youtube-nocookie.com/embed/Abcdef123_-?autoplay=0&playsinline=1'
 assert frame.get_attribute('referrerpolicy')=='strict-origin'
 assert 'allow-popups' not in frame.get_attribute('sandbox')
 page.frame_locator('iframe[title="Video YouTube"]').get_by_text('Fixture player; no real video content.').wait_for()
 assert external==['https://www.youtube-nocookie.com/embed/Abcdef123_-?autoplay=0&playsinline=1'],external
 post.get_by_role('button',name='Tutup video').click();assert post.locator('iframe').count()==0
 own='/profile/00000000-0000-4000-8000-000000000011'
 page.goto(origin+own);page.get_by_role('link',name='Ubah kata sandi').click();page.wait_for_url(origin+own+'/password')
 page.locator('[name=current]').fill('synthetic-only')
 page.locator('[name=password]').fill('BrowserSyntheticPassword2027!')
 page.locator('[name=confirmation]').fill('BrowserSyntheticPassword2027!')
 page.get_by_role('button',name='Simpan kata sandi (uji)').click()
 page.get_by_role('status').get_by_text('Kata sandi berhasil diubah.').wait_for()
 for name in ['current','password','confirmation']:assert page.locator('[name='+name+']').input_value()==''
 # Restore only the synthetic fixture account; verify current account UI still works.
 page.locator('[name=current]').fill('BrowserSyntheticPassword2027!')
 page.locator('[name=password]').fill('synthetic-only')
 page.locator('[name=confirmation]').fill('synthetic-only')
 page.get_by_role('button',name='Simpan kata sandi (uji)').click()
 page.get_by_role('status').get_by_text('Kata sandi berhasil diubah.').wait_for()
 page.goto(origin+own);assert page.get_by_role('link',name='Ubah kata sandi').count()==1
 assert not errors,errors
 print('Actual Chromium: zero eager YouTube requests, one fixed privacy-enhanced synthetic iframe after click, close removes it, own password changed/restored with provider check and cleared inputs; no real external content or JS errors.')
 b.close()
