from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
pid='00000000-0000-4000-8000-000000000100'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
  page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('[name=email]').fill(email);page.locator('[name=password]').fill('synthetic-only')
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed');return page
 friend=login('friend@example.invalid');friend.goto(origin+'/app/post/'+pid)
 form=friend.locator('form.reply-form').first;form.locator('textarea').fill('Komentar browser tayangan sintetis');form.get_by_role('button',name='Kirim komentar (uji)').click()
 friend.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=False).wait_for()
 form.locator('[name=terms]').check();form.get_by_role('button',name='Kirim komentar (uji)').click()
 friend.get_by_text('Komentar browser tayangan sintetis',exact=True).wait_for()
 a=login('approved@example.invalid')
 with a.expect_response(lambda r:r.url==origin+'/api/comment-views' and r.request.method=='POST',timeout=30000) as seen:
  a.goto(origin+'/app/post/'+pid)
  marker=a.locator('[data-impression-comment]').filter(has_text='Komentar browser tayangan sintetis')
  marker.evaluate("el=>el.scrollIntoView({block:'center'})")
 rr=seen.value;assert rr.status==200 and rr.json()['rows'],rr.json()
 marker.get_by_text('1 tayangan',exact=True).wait_for()
 a.goto(origin+'/profile/00000000-0000-4000-8000-000000000011?discussion='+pid)
 a.locator('[data-impression-comment]').filter(has_text='Komentar browser tayangan sintetis').get_by_text('1 tayangan',exact=True).wait_for()
 friend.goto(origin+'/app/post/'+pid);friend.get_by_role('button',name='Simpan',exact=True).click()
 friend.goto(origin+'/saved');friend.get_by_role('button',name='Hapus dari tersimpan').click()
 friend.get_by_text('Belum ada postingan tersimpan.',exact=True).wait_for()
 admin=login('directory0@example.invalid');admin.get_by_role('link',name='Super Admin Center').wait_for();nav=admin.get_by_role('navigation',name='Navigasi utama');assert nav.is_visible();assert nav.get_by_role('link',name='Inbox').is_visible();nav.get_by_role('link',name='Profil').click();admin.wait_for_url(origin+'/profile/00000000-0000-4000-8000-000000001000');admin.goto(origin+'/admin/quota')
 admin.get_by_text('Database Supabase',exact=True).wait_for()
 admin.get_by_text('Atur pembatasan media sementara',exact=True).click()
 admin.locator('[name=mode]').select_option('2');admin.locator('[name=reason]').fill('Simulasi browser terisolasi');admin.locator('[name=confirm]').check();admin.get_by_role('button',name='Terapkan').click()
 admin.get_by_text('Pembatasan media sementara sampai',exact=False).wait_for()
 admin.get_by_text('Atur pembatasan media sementara',exact=True).click()
 admin.locator('[name=mode]').select_option('0');admin.locator('[name=reason]').fill('Kembalikan simulasi terisolasi');admin.locator('[name=confirm]').check();admin.get_by_role('button',name='Terapkan').click()
 admin.get_by_text('Database Supabase',exact=True).wait_for()
 assert not admin.get_by_text('Pembatasan media sementara sampai',exact=False).count()
 assert not errors,errors
 print('Actual Chromium: nested comment dwell + persisted profile count, saved removal, super-admin quota mode set/reset, no JS errors.')
 b.close()
