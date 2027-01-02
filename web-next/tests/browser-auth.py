from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
token=os.environ['FAM_TEST_CONFIRMATION']
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True);page=ctx.new_page();errs=[]
 page.on('pageerror',lambda e:errs.append(str(e)))
 page.goto(origin+'/');page.locator('input[name=email]').fill('browser-new@example.invalid');page.locator('input[name=password]').fill('synthetic-only')
 page.get_by_role('button',name='Buat akun baru (uji)').click();page.get_by_text('Ini hanya simulasi',exact=False).wait_for()
 page.goto(origin+'/auth/confirm#type=signup&token_hash='+token)
 page.get_by_role('button',name='Konfirmasi email').wait_for()
 assert page.url==origin+'/auth/confirm',page.url
 page.get_by_role('button',name='Konfirmasi email').click();page.wait_for_url(origin+'/feed')
 page.get_by_role('heading',name='Ajukan keanggotaan').wait_for()
 page.locator('input[name=name]').fill('Alumni browser uji')
 page.locator('input[name=city]').fill('Jepara')
 page.get_by_role('button',name='Ajukan keanggotaan').click()
 page.wait_for_load_state('networkidle')
 page.get_by_text('Keanggotaan belum terverifikasi.',exact=False).wait_for(timeout=3000)
 assert page.get_by_role('heading',name='Ajukan keanggotaan').count()==0
 assert page.request.get(origin+'/admin').status==403
 assert not errs,errs
 print('Browser actual: signup simulation, explicit fragment confirmation, pending application, no admin access, no JS errors.')
 b.close()
