from playwright.sync_api import sync_playwright,expect
from PIL import Image
from pathlib import Path
import os,json
origin=os.getenv("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.getenv("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
src=out/'inline-square.png';Image.new('RGB',(480,480),(130,177,145)).save(src)
aid='00000000-0000-4000-8000-000000000011'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  page=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True).new_page()
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 visitor=login('friend@example.invalid');visitor.goto(origin+'/profile/'+aid)
 post=visitor.locator('article.post').filter(has_text='Data khusus pengujian Amin').first
 post.get_by_role('link',name='Komentar dan balasan').click()
 inline=visitor.locator('.inline-discussion');expect(inline).to_be_visible();assert '/profile/'+aid in visitor.url and '/app/post/' not in visitor.url
 editor=inline.locator('form.reply-form').first;editor.locator('textarea').fill('Komentar langsung di profil')
 editor.get_by_role('button',name='Kirim komentar').click();inline.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 editor.locator('input[name=terms]').check();editor.get_by_role('button',name='Kirim komentar').click();inline.get_by_text('Komentar langsung di profil',exact=True).wait_for();assert '/profile/'+aid in visitor.url
 c=inline.locator('article.comment').filter(has_text='Komentar langsung di profil');c.get_by_text('Balas',exact=True).first.click()
 reply=c.locator('.reply-form').first;reply.locator('input[type=file]').set_input_files(str(src));reply.get_by_role('button',name='Kirim balasan').click()
 img=inline.locator('.thread-reply img');expect(img).to_be_visible();img.evaluate('(i)=>i.decode()');assert img.evaluate('(i)=>i.naturalWidth===480&&i.naturalHeight===480')
 assert '/profile/'+aid in visitor.url and '/app/post/' not in visitor.url
 owner=login('approved@example.invalid');owner.goto(visitor.url)
 owner.locator('.inline-discussion').get_by_text('Komentar langsung di profil',exact=True).wait_for();owner.locator('.inline-discussion .thread-reply img').evaluate('(i)=>i.decode()')
 visitor.screenshot(path=str(out/'inline.png'),full_page=False)
 visitor.get_by_role('link',name='Tutup komentar').click();expect(visitor.locator('.inline-discussion')).to_have_count(0)
 assert '/profile/'+aid in visitor.url and not errors,errors
 print(json.dumps({'stays_on_profile':True,'terms':True,'comment':True,'nested_photo_reply':True,'second_viewer_same_thread':True,'close_inline':True,'errors':errors}))
 b.close()
