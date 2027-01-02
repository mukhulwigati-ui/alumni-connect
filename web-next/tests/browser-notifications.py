from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
id='00000000-0000-4000-8000-000000000100'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
  page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('[name=email]').fill(email);page.locator('[name=password]').fill('synthetic-only')
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed');return page
 a=login('approved@example.invalid');f=login('friend@example.invalid')
 f.goto(origin+'/app/post/'+id)
 f.locator('form.reply-form textarea').first.fill('Notifikasi browser sintetis')
 f.get_by_role('button',name='Kirim komentar (uji)').click()
 f.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=False).wait_for()
 f.locator('input[name=terms]').check()
 f.get_by_role('button',name='Kirim komentar (uji)').click()
 f.get_by_text('Notifikasi browser sintetis',exact=True).wait_for()
 a.reload();nav=a.locator('a[href="/notifications"]');nav.wait_for();assert '(1)' in nav.inner_text(),nav.inner_text();nav.click();a.wait_for_url(origin+'/notifications')
 row=a.locator('article.notif-row').filter(has_text='Notifikasi browser sintetis')
 row.get_by_role('button',name='Buka dan tandai dibaca').click()
 a.wait_for_url(origin+'/app/post/'+id+'#comment-*')
 a.get_by_text('Notifikasi browser sintetis',exact=True).wait_for()
 a.goto(origin+'/notifications');row=a.locator('article.notif-row').filter(has_text='Notifikasi browser sintetis')
 assert row.get_by_role('link',name='Buka postingan').count()==1
 admin=login('directory0@example.invalid');admin.goto(origin+'/notifications');admin.get_by_text('Pendaftaran anggota baru',exact=True).wait_for()
 assert not errors,errors
 print('Actual Chromium: reply creates unread badge, recipient opens and marks, registration alert visible to administrator, no JS errors.')
 b.close()
