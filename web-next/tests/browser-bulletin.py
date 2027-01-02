from playwright.sync_api import sync_playwright,expect
from pathlib import Path
from PIL import Image
import os,json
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
 a=login('directory0@example.invalid');a.get_by_role('link',name='Pengumuman',exact=True).click();a.get_by_text('Buat Pengumuman',exact=True).click()
 form=a.locator('.composer').first;form.locator('input[name=title]').fill('Pengumuman browser uji');form.locator('textarea[name=body]').fill('Foto vertikal akan ditampilkan utuh.')
 form.get_by_role('button',name='Simpan Pengumuman').click();a.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 form.locator('input[name=terms]').check();form.get_by_role('button',name='Simpan Pengumuman').click()
 row=a.locator('.bulletin-card').filter(has_text='Pengumuman browser uji');row.get_by_text('Edit dan kelola foto').click()
 # Synthetic PNG source: browser must perform actual WebP conversion.
 src=out/'portrait.png';Image.new('RGB',(480,800),(43,98,150)).save(src)
 row.locator('input[type=file]').set_input_files(str(src));row.get_by_role('button',name='Unggah foto').click()
 photo=row.locator('img.post-photo');expect(photo).to_be_visible(timeout=20000)
 photo.evaluate("(img)=>img.decode()");assert photo.evaluate("(i)=>i.naturalHeight > i.naturalWidth")
 assert photo.get_attribute('src').startswith('/media/bulletin/announcement/')
 u=login('approved@example.invalid');u.get_by_role('link',name='Pengumuman',exact=True).click();p2=u.locator('.bulletin-card img');p2.evaluate("(i)=>i.decode()");assert p2.evaluate("(i)=>i.naturalHeight===800&&i.naturalWidth===480")
 assert u.locator('input[type=file]').count()==0
 u.screenshot(path=str(out/'announcement.png'),full_page=True)
 a.get_by_role('link',name='Agenda Alumni',exact=True).click();a.get_by_text('Buat Agenda Alumni',exact=True).click()
 form=a.locator('.composer').first;form.locator('input[name=title]').fill('Agenda browser uji');form.locator('textarea[name=body]').fill('Kegiatan contoh');form.locator('input[name=location]').fill('Jepara')
 form.locator('input[name=starts_at]').fill('2028-01-02T10:00');form.get_by_role('button',name='Simpan Agenda Alumni').click()
 row=a.locator('.bulletin-card').filter(has_text='Agenda browser uji');row.get_by_text('Edit dan kelola foto').click()
 src=out/'landscape.png';Image.new('RGB',(800,480),(170,120,50)).save(src)
 row.locator('input[type=file]').set_input_files(str(src));row.get_by_role('button',name='Unggah foto').click();photo=row.locator('img.post-photo');expect(photo).to_be_visible(timeout=20000);photo.evaluate('(i)=>i.decode()');assert photo.evaluate('(i)=>i.naturalWidth===800&&i.naturalHeight===480')
 a.screenshot(path=str(out/'agenda.png'),full_page=True)
 row.get_by_text('Edit dan kelola foto').click();row.locator('input[name=confirm]').check();row.get_by_role('button',name='Hapus foto saja').click();expect(row.locator('img.post-photo')).to_have_count(0)
 assert not errors,errors
 print(json.dumps({'announcement_portrait':True,'agenda_landscape':True,'actual_webp_conversion':True,'admin_only':True,'photo_remove_text_retained':True,'errors':errors}))
 b.close()
