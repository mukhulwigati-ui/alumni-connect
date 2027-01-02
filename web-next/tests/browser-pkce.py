from playwright.sync_api import sync_playwright
import json,os,sys
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True);page=ctx.new_page();errs=[]
 page.on('pageerror',lambda e:errs.append(str(e)))
 page.goto(origin+'/');page.locator('[name=email]').fill('browser-pkce@example.invalid');page.locator('[name=password]').fill('synthetic-only')
 page.get_by_role('button',name='Buat akun baru (uji)').click();page.get_by_text('Ini hanya simulasi',exact=False).wait_for()
 print('READY',flush=True)
 proof=json.loads(sys.stdin.readline())
 page.goto(origin+'/auth/confirm?purpose=signup&sb_flow_id='+proof['flowId']+'&code='+proof['code'])
 page.get_by_role('button',name='Konfirmasi email').wait_for();assert page.url==origin+'/auth/confirm'
 page.get_by_role('button',name='Konfirmasi email').click();page.wait_for_url(origin+'/auth/confirmed')
 assert not any(x['name']=='fam-preview-auth' or x['name'].startswith('fam-preview-auth.') for x in ctx.cookies())
 assert page.request.get(origin+'/feed',max_redirects=0).status==303
 page.get_by_role('link',name='Masuk ke FAMEDIA').click()
 page.locator('[name=email]').fill('browser-pkce@example.invalid');page.locator('[name=password]').fill('synthetic-only')
 page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed')
 page.get_by_role('heading',name='Ajukan keanggotaan').wait_for()
 assert not errs,errs
 print('Actual browser: same-device PKCE callback, URL cleared, explicit confirmation and login, no automatic session.')
 ctx.close();b.close()
