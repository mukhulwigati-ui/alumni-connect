from playwright.sync_api import sync_playwright,expect
import os,json
from pathlib import Path
origin=os.environ.get("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.environ.get("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
chromium=os.environ.get("CHROMIUM_PATH")
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=chromium,headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 ctx=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True)
 page=ctx.new_page();errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
 page.goto(origin+'/');page.locator('input[name=email]').fill('approved@example.invalid');page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed')
 page.get_by_role('link',name='Teman Alumni').click();page.wait_for_url('**/directory');page.locator('.member-row').first.wait_for()
 assert page.locator('.member-row').count()==20
 page.locator('#search').fill('@amin');page.get_by_role('button',name='Cari').click();page.wait_for_url("**/directory?*");expect(page.locator(".member-row")).to_have_count(1)
 page.get_by_role('link',name='Amin (uji)',exact=True).click();page.wait_for_url('**/profile/*')
 for cls,dims in [('.member-image.avatar img',(240,240)),('.member-image.banner img',(360,240))]:
  img=page.locator(cls);img.evaluate('(img)=>img.decode()');assert img.evaluate('(img)=>[img.naturalWidth,img.naturalHeight]')==list(dims)
 with ctx.expect_page() as popup:
  page.get_by_role('link',name='Lihat foto profil Amin (uji)').click()
 full=popup.value;full.wait_for_load_state();assert '/media/profile/' in full.url;assert full.locator('img').count()==1;full.close()
 page.get_by_text('Edit profil',exact=True).click();page.locator('input[name=display_name]').fill('Amin Browser (uji)');page.locator('input[name=mention_handle]').fill('amin_browser');page.locator('textarea[name=bio]').fill('Bio browser uji')
 page.get_by_role('button',name='Simpan profil (uji)').click();page.get_by_text('Setujui ketentuan layanan terlebih dahulu.').wait_for();page.locator('input[name=terms]').check();page.get_by_role('button',name='Simpan profil (uji)').click();page.get_by_role('heading',name='Amin Browser (uji)').wait_for()
 card=page.locator('article.post').filter(has_text='Data khusus pengujian Amin (uji)');card.get_by_role('button',name='Sematkan').click();page.get_by_text('📌 Disematkan',exact=True).wait_for();assert page.locator('article.post').filter(has_text='Data khusus pengujian Amin (uji)').count()==1
 page.screenshot(path=str(out/'profile.png'),full_page=True)
 page.get_by_role('button',name='Lepas sematan').click();page.get_by_role('button',name='Sematkan').first.wait_for();assert not page.get_by_text('📌 Disematkan',exact=True).count()
 card=page.locator('article.post').filter(has_text='Data khusus pengujian Amin (uji)');card.get_by_role('link',name='Komentar dan balasan').click();page.get_by_role('button',name='Simpan',exact=True).click();page.get_by_role('button',name='Tersimpan',exact=True).wait_for()
 page.get_by_role('link',name='Kembali ke Beranda').click();page.get_by_role('link',name='Tersimpan',exact=True).click();page.get_by_role('heading',name='Postingan tersimpan').wait_for();page.get_by_text('Data khusus pengujian Amin (uji)',exact=True).wait_for()
 assert not errors,errors
 print(json.dumps({'mobile_directory_search':True,'avatar_banner_decode':True,'photo_full_click':True,'profile_edit_terms':True,'pin_unpin':True,'saved_view':True,'errors':errors}))
 b.close()
