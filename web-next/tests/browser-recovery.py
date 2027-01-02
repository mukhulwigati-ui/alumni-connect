from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
token=os.environ['FAM_TEST_INVITE']
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True);page=ctx.new_page();errs=[]
 page.on('pageerror',lambda e:errs.append(str(e)))
 page.goto(origin+'/auth/confirm#type=invite&token_hash='+token)
 page.get_by_role('button',name='Simpan kata sandi').wait_for()
 assert page.url==origin+'/auth/confirm'
 assert not page.request.get(origin+'/feed',max_redirects=0).ok
 page.locator('input[name=password]').fill('browser-new-synthetic-password')
 page.locator('input[name=confirmation]').fill('browser-new-synthetic-password')
 page.get_by_role('button',name='Simpan kata sandi').click()
 page.wait_for_url(origin+'/auth/done')
 assert not any(x['name'].startswith('fam-preview-auth') for x in ctx.cookies())
 assert not page.request.get(origin+'/feed',max_redirects=0).ok
 page.get_by_role('link',name='Masuk ke FAMEDIA').click()
 page.locator('input[name=email]').fill('browser-invite@example.invalid')
 page.locator('input[name=password]').fill('browser-new-synthetic-password')
 page.get_by_role('button',name='Masuk (uji)').click()
 page.wait_for_url(origin+'/feed');page.get_by_role('heading',name='Ajukan keanggotaan').wait_for()
 assert not errs,errs
 print('Browser actual: fragment invitation, password update, no recovery cookies, deliberate login, pending membership, zero JS errors.')
 ctx.close();b.close()
