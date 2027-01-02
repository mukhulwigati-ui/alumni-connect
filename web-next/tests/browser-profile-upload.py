from playwright.sync_api import sync_playwright,expect
from PIL import Image
from pathlib import Path
import os,json
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
avatar=out/'avatar.png';Image.new('RGB',(480,800),(60,140,200)).save(avatar)
banner=out/'banner.png';Image.new('RGB',(1500,500),(173,132,62)).save(banner)
aid='00000000-0000-4000-8000-000000000011'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 a=login('approved@example.invalid');a.goto(origin+'/profile/'+aid)
 editor=a.locator('.profile-photo-editor').filter(has_text='Edit foto profil');editor.locator('summary').click();editor.locator('input[type=file]').set_input_files(str(avatar));expect(editor.locator('.photo-preview img')).to_be_visible()
 editor.get_by_role('button',name='Simpan foto profil').click();editor.get_by_text('Setujui ketentuan layanan terlebih dahulu.').wait_for()
 editor.locator('input[type=checkbox]').check();editor.get_by_role('button',name='Simpan foto profil').click();expect(a.locator('.profile-avatar img')).to_be_visible();a.locator('.profile-avatar img').evaluate('(i)=>i.decode()')
 assert a.locator('.profile-avatar img').evaluate('(i)=>i.naturalHeight===512&&i.naturalWidth===307')
 editor=a.locator('.profile-photo-editor').filter(has_text='Edit banner');editor.locator('summary').click();editor.locator('input[type=file]').set_input_files(str(banner));expect(editor.locator('.photo-preview img')).to_be_visible()
 editor.get_by_role('button',name='Simpan banner').click();expect(a.locator('.member-image.banner img')).to_be_visible()
 a.locator('.member-image.banner img').evaluate('(i)=>i.decode()');assert a.locator('.member-image.banner img').evaluate('(i)=>i.naturalWidth===1500&&i.naturalHeight===500')
 u=login('friend@example.invalid');u.goto(origin+'/profile/'+aid);assert u.locator('.profile-photo-editor').count()==0
 u.locator('.profile-avatar img').evaluate('(i)=>i.decode()');assert u.locator('.profile-avatar img').evaluate('(i)=>i.naturalHeight===512')
 u.locator('.member-image.banner img').evaluate('(i)=>i.decode()');assert u.locator('.member-image.banner img').evaluate('(i)=>i.naturalWidth===1500')
 assert u.evaluate('document.documentElement.scrollWidth<=window.innerWidth')
 with u.expect_popup() as popup:u.locator('.profile-avatar a').click()
 full=popup.value;full.wait_for_load_state();assert full.url.startswith(origin+'/media/profile/')
 u.screenshot(path=str(out/'profile.png'),full_page=False)
 assert not errors,errors
 print(json.dumps({'avatar_portrait_preserved':True,'banner_1500x500':True,'preview_confirmation':True,'second_viewer_updated_images':True,'full_size_view':True,'errors':errors}))
 b.close()
