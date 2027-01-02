from playwright.sync_api import sync_playwright,expect
from PIL import Image
from pathlib import Path
import os,json
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
src=out/'produk.png';Image.new('RGB',(720,480),(169,118,72)).save(src)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 a=login('approved@example.invalid');a.get_by_role('link',name='Konsul',exact=True).click()
 a.get_by_text('Konsul Anda',exact=False).wait_for();assert a.evaluate('document.documentElement.scrollWidth<=window.innerWidth');assert a.locator('#city-search').evaluate('(i)=>i.clientWidth')>150;a.screenshot(path=str(out/'konsul.png'),full_page=False)
 a.locator('.konsul-card').filter(has=a.get_by_text('Jepara',exact=True)).click();a.get_by_role('heading',name='Konsul Jepara',exact=True).wait_for()
 assert a.get_by_text('Salim (uji)',exact=True).count()==0
 a.get_by_role('link',name='Diskusi',exact=True).click();a.get_by_text('Data khusus pengujian Amin (uji)',exact=True).wait_for()
 a.goto(origin+'/umkm');a.get_by_text('Pasang produk atau jasa',exact=True).click()
 form=a.locator('.composer');form.locator('input[name=name]').fill('Kopi alumni sintetis');form.locator('input[name=price]').fill('Rp50.000');form.locator('textarea[name=description]').fill('Produk contoh pengujian.');form.locator('input[name=number]').fill('12025550123')
 form.locator('input[name=contactConsent]').check();form.locator('input[type=file]').set_input_files(str(src))
 form.get_by_role('button',name='Terbitkan promosi').click();a.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 form.locator('input[name=terms]').check()
 if not form.locator('input[name=contactConsent]').is_checked():form.locator('input[name=contactConsent]').check()
 form.get_by_role('button',name='Terbitkan promosi').click()
 item=a.locator('.market-item').filter(has_text='Kopi alumni sintetis');item.wait_for();img=item.locator('img.post-photo');expect(img).to_be_visible();img.evaluate('(i)=>i.decode()');assert img.evaluate('(i)=>i.naturalWidth===720&&i.naturalHeight===480')
 item.get_by_text('Kelola promosi',exact=True).click();status=item.locator('form').filter(has_text='Konfirmasi ketersediaan');status.locator('input[name=confirm]').check();status.get_by_role('button',name='Tandai Habis').click()
 expect(item.get_by_text('Habis',exact=True).first).to_be_visible()
 f=login('friend@example.invalid');f.goto(origin+'/umkm?category=Kuliner');card=f.locator('.market-item').filter(has_text='Kopi alumni sintetis');expect(card).to_be_visible();assert card.get_by_role('link',name='Hubungi penjual via WhatsApp').get_attribute('href')=='https://wa.me/12025550123';assert card.get_by_text('Kelola promosi',exact=True).count()==0
 assert f.evaluate('document.documentElement.scrollWidth<=window.innerWidth');card.scroll_into_view_if_needed();f.screenshot(path=str(out/'umkm.png'),full_page=False)
 f.goto(origin+'/konsul?city=jepara&tab=umkm');f.get_by_text('Kopi alumni sintetis',exact=True).wait_for()
 blocked=login('second@example.invalid');blocked.goto(origin+'/umkm');assert blocked.get_by_text('Kopi alumni sintetis',exact=True).count()==0
 assert not errors,errors
 print(json.dumps({'konsul_own_group':True,'visible_members_discussion':True,'marketplace_photo':True,'owner_status':True,'member_contact_only':True,'blocked_hidden':True,'errors':errors}))
 b.close()
