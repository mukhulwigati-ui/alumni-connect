from playwright.sync_api import sync_playwright,expect
from pathlib import Path
import os,json
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 a=login('approved@example.invalid')
 expect(a.locator('article.post')).to_have_count(20);first=a.locator('article.post').evaluate_all("(rows)=>rows.map(x=>x.dataset.postId)")
 a.get_by_role('link',name='Muat postingan lebih lama').click();a.wait_for_url('**/feed?mode=latest&before=**')
 second=a.locator('article.post').evaluate_all("(rows)=>rows.map(x=>x.dataset.postId)")
 assert len(first)==20 and second and not set(first)&set(second)
 a.get_by_role('link',name='Untuk Anda',exact=True).click();a.wait_for_url('**/feed?mode=ranked');expect(a.locator('article.post')).to_have_count(20)
 assert set(first)==set(a.locator('article.post').evaluate_all("(rows)=>rows.map(x=>x.dataset.postId)"))
 a.get_by_role('link',name='Terbaru',exact=True).click();a.wait_for_url('**/feed')
 form=a.locator('.composer');form.locator('textarea').fill('Kelola postingan browser #kelola')
 form.get_by_role('button',name='Posting (uji)').click();a.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for();form.locator('input[name=terms]').check();form.get_by_role('button',name='Posting (uji)').click()
 a.locator('article.post').filter(has_text='Kelola postingan browser #kelola').wait_for()
 a.locator('#post-search').fill('#kelola');a.get_by_role('button',name='Cari',exact=True).click();expect(a.locator('article.post')).to_have_count(1)
 a.locator('article.post').get_by_role('link',name='Opsi',exact=True).click();a.wait_for_url('**/app/post/*');url=a.url.split('#')[0]
 opts=a.locator('#post-options');edit=opts.locator('details').filter(has_text='Edit postingan');edit.locator('summary').click();edit.locator('textarea').fill('Tulisan diperbarui browser #kelola');edit.get_by_role('button',name='Simpan perubahan').click()
 a.get_by_text('Tulisan diperbarui browser #kelola',exact=True).first.wait_for()
 audience=opts.locator('details').filter(has_text='Ubah audiens');audience.locator('summary').click();audience.locator('input[name=publicConsent]').check();audience.get_by_role('button',name='Jadikan publik').click();a.get_by_text('Publik (uji)',exact=True).wait_for()
 audience.locator('summary').click();audience.get_by_role('button',name='Jadikan khusus FAM').click();a.get_by_text('Khusus FAM',exact=True).wait_for()
 f=login('friend@example.invalid');f.goto(url);assert f.get_by_text('Edit postingan',exact=True).count()==0
 report=f.locator('#post-options details').filter(has_text='Laporkan postingan');report.locator('summary').click();report.locator('textarea').fill('Laporan browser sintetis');report.get_by_role('button',name='Kirim laporan').click();f.get_by_text('Laporan diterima. Pengelola akan meninjaunya.',exact=True).wait_for()
 admin=login('directory0@example.invalid');admin.goto(origin+'/admin?view=posts');admin.get_by_text('Laporan browser sintetis',exact=False).wait_for()
 a.screenshot(path=str(out/'post-options.png'),full_page=False)
 delete=opts.locator('details').filter(has_text='Hapus postingan');delete.locator('summary').click();delete.locator('input[name=confirm]').check();delete.get_by_role('button',name='Hapus postingan').click();a.wait_for_url('**/feed')
 assert f.goto(url).status==404
 assert not errors,errors
 print(json.dumps({'stable_page':True,'optional_ranking_same_rows':True,'hashtag':True,'edit':True,'public_private':True,'report_admin_queue':True,'confirmed_delete':True,'errors':errors}))
 b.close()
