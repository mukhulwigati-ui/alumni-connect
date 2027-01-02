from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
peer='00000000-0000-4000-8000-000000000015'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
  page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('[name=email]').fill(email);page.locator('[name=password]').fill('synthetic-only')
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed');return page
 a=login('approved@example.invalid');a.goto(origin+'/profile/'+peer)
 a.get_by_text('Kontrol interaksi',exact=True).click()
 report=a.locator('form').filter(has=a.get_by_role('button',name='Laporkan profil'))
 report.locator('[name=reason]').fill('Laporan browser sintetis')
 report.locator('[name=confirm]').check();report.get_by_role('button',name='Laporkan profil').click()
 a.get_by_text('Laporan profil diterima untuk ditinjau pengelola.',exact=True).wait_for()
 m=login('directory2@example.invalid');m.goto(origin+'/admin?view=profiles');m.get_by_text('Laporan browser sintetis',exact=False).wait_for()
 a.get_by_text('Kontrol interaksi',exact=True).click()
 mute=a.locator('form').filter(has=a.get_by_role('button',name='Mute alumni'))
 mute.locator('[name=confirm]').check();mute.get_by_role('button',name='Mute alumni').click()
 a.get_by_text('Postingan, notifikasi, dan obrolan alumni ini dibisukan.',exact=False).wait_for()
 assert a.get_by_role('heading',name='Ukasyah (uji)').count()==1
 assert a.locator('.profile-details').get_by_text('Alumni ini dibisukan.',exact=False).count()>=1
 assert a.get_by_role('link',name='Kirim pesan').count()==0
 a.get_by_text('Kontrol interaksi',exact=True).click()
 block=a.locator('form').filter(has=a.get_by_role('button',name='Blokir alumni'))
 block.locator('[name=confirm]').check();block.get_by_role('button',name='Blokir alumni').click()
 a.wait_for_url(origin+'/inbox/preferences')
 assert a.get_by_text('Ukasyah (uji)',exact=True).count()==2 # block and mute
 assert a.goto(origin+'/profile/'+peer).status==404
 a.goto(origin+'/inbox/preferences')
 a.locator('article.member-row').filter(has_text='Ukasyah (uji)').filter(has_text='Diblokir').get_by_role('button',name='Buka blokir').click()
 assert a.goto(origin+'/profile/'+peer).status==200
 a.goto(origin+'/inbox/preferences')
 a.locator('article.member-row').filter(has_text='Ukasyah (uji)').filter(has_text='Dibisukan').get_by_role('button',name='Batalkan mute').click()
 assert not a.get_by_text('Ukasyah (uji)',exact=True).count()
 assert not errors,errors
 print('Actual Chromium: profile report reaches moderator; mute preserves profile; block hides profile; own unblock/unmute restore, no JS errors.')
 b.close()
