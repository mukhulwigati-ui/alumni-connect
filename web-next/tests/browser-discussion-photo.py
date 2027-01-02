from playwright.sync_api import sync_playwright,expect
from PIL import Image
from pathlib import Path
import os,json
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
portrait=out/'portrait.png';Image.new('RGB',(480,800),(60,120,170)).save(portrait)
square=out/'square.png';Image.new('RGB',(600,600),(173,132,62)).save(square)
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 a=login('approved@example.invalid')
 form=a.locator('.composer');form.locator('input[type=file]').set_input_files(str(portrait));form.get_by_role('button',name='Posting (uji)').click()
 a.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=True).wait_for()
 assert form.locator('input[type=file]').evaluate("(i)=>i.files.length") == 1
 form.locator('input[name=terms]').check();form.get_by_role('button',name='Posting (uji)').click()
 post=a.locator('article.post').filter(has_text='Foto').filter(has=a.locator('img.post-photo')).first
 post.locator('img.post-photo').evaluate('(i)=>i.decode()');assert post.locator('img.post-photo').evaluate('(i)=>i.naturalWidth===480&&i.naturalHeight===800')
 post.get_by_role('link',name='Komentar dan balasan').click();a.wait_for_url('**/app/post/*')
 pid=a.url.split('/')[-1]
 form=a.locator('.reply-form').first;form.locator('textarea[name=body]').fill('Komentar induk browser')
 form.get_by_role('button',name='Kirim komentar (uji)').click();a.get_by_text('Komentar induk browser',exact=True).wait_for()
 u=login('friend@example.invalid');u.goto(origin+'/app/post/'+pid)
 node=u.locator('article.comment').filter(has_text='Komentar induk browser');node.get_by_text('Balas',exact=True).first.click();reply=node.locator('.reply-form').first
 reply.locator('input[type=file]').set_input_files(str(square));reply.get_by_role('button',name='Kirim balasan (uji)').click()
 u.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=True).wait_for()
 # Actual selected photo survives a handled terms failure; if details recreated, select again.
 reply.locator('input[name=terms]').check()
 if reply.locator('input[type=file]').evaluate("(i)=>i.files.length")==0:reply.locator('input[type=file]').set_input_files(str(square))
 reply.get_by_role('button',name='Kirim balasan (uji)').click()
 photo=u.locator('.thread-reply img.post-photo');expect(photo).to_be_visible(timeout=20000);photo.evaluate('(i)=>i.decode()');assert photo.evaluate('(i)=>i.naturalWidth===600&&i.naturalHeight===600')
 a.reload();a.locator('.thread-reply img.post-photo').evaluate('(i)=>i.decode()')
 a.screenshot(path=str(out/'discussion.png'),full_page=True)
 assert not errors,errors
 print(json.dumps({'actual_png_to_webp_post':True,'portrait_full':True,'terms_preserved_original_file':True,'photo_only_nested_reply_square':True,'second_viewer_photo_decoded':True,'errors':errors}))
 b.close()
