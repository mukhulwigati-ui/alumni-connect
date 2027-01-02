from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
id='00000000-0000-4000-8000-000000000100'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True);page=ctx.new_page();errs=[]
 page.on('pageerror',lambda e:errs.append(str(e)))
 assert page.goto(origin+'/post/'+id).status==404
 page.goto(origin+'/app/post/'+id);page.wait_for_url(origin+'/?post='+id)
 page.locator('[name=email]').fill('approved@example.invalid');page.locator('[name=password]').fill('synthetic-only')
 page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/app/post/'+id)
 assert page.reload().status==200
 page.get_by_text('Data khusus pengujian Amin (uji)',exact=False).wait_for()
 photo=page.locator('.post-photo').first;photo.scroll_into_view_if_needed();photo.evaluate('(img)=>img.decode()')
 assert photo.evaluate('(img)=>[img.naturalWidth,img.naturalHeight]')==[240,360]
 assert page.goto(origin+'/post/'+id).status==404
 assert 'Data khusus pengujian Amin' not in page.locator('body').inner_text()
 other=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True);blocked=other.new_page()
 blocked.goto(origin+'/');blocked.locator('[name=email]').fill('second@example.invalid');blocked.locator('[name=password]').fill('synthetic-only')
 blocked.get_by_role('button',name='Masuk (uji)').click();blocked.wait_for_url(origin+'/feed')
 assert blocked.goto(origin+'/app/post/'+id).status==404
 assert 'Data khusus pengujian Amin' not in blocked.locator('body').inner_text()
 assert not errs,errs
 print('Actual Chromium: old shared alias not owned by candidate; login preserves member link; direct reload and photo decode; blocked member denied.')
 ctx.close();other.close();b.close()
