from playwright.sync_api import sync_playwright,expect
import os,json
from pathlib import Path
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed')
  return page
 a=login('directory0@example.invalid');a.goto(origin+'/profile/00000000-0000-4000-8000-000000001000')
 a.get_by_role('link',name='Pusat Pengelolaan FAM').click();a.get_by_role('heading',name='Super Admin Center').wait_for()
 assert a.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
 a.screenshot(path=str(out/'management.png'),full_page=True)
 a.get_by_role('link',name='Ada notifikasi pendaftaran baru').click();a.get_by_text('Pendaftaran menunggu pemeriksaan',exact=True).wait_for()
 a.locator('input[name=confirm]').check();a.get_by_role('button',name='Tandai dibaca').click();a.get_by_text('Dibaca',exact=False).wait_for()
 a.get_by_role('link',name='Tinjau pendaftaran').click()
 row=a.locator('.admin-row').filter(has_text='Calon alumni uji');row.locator('input[name=confirm]').check();row.get_by_role('button',name='Setujui').click();expect(a.get_by_text('Calon alumni uji',exact=True)).to_have_count(0)
 m=login('directory2@example.invalid');m.goto(origin+'/admin');m.get_by_role('heading',name='Moderator Center').wait_for()
 assert m.get_by_role('link',name='Pendaftaran',exact=True).count()==0
 assert m.goto(origin+'/admin?view=roles').status==403
 u=login('approved@example.invalid');assert u.goto(origin+'/admin').status==403
 assert not errors,errors
 print(json.dumps({'super_admin_profile_entry':True,'mobile_width':True,'unread_registration':True,'mark_read_and_approve':True,'moderator_scope':True,'ordinary_denied':True,'errors':errors}))
 b.close()
