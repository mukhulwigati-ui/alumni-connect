from playwright.sync_api import sync_playwright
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
 page.locator('#post-text').fill('Postingan browser uji 😀');assert page.locator('#audience').input_value()=='private'
 page.get_by_role('button',name='Posting (uji)').click();page.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 assert page.locator('#post-text').input_value()=='Postingan browser uji 😀'
 page.locator('input[name=terms]').check();page.get_by_role('button',name='Posting (uji)').click();page.get_by_text('Postingan browser uji 😀',exact=True).wait_for()
 article=page.locator('article.post').filter(has_text='Postingan browser uji 😀');assert article.get_by_text('Khusus FAM').count()==1
 article.get_by_role('link',name='Komentar dan balasan').click();page.wait_for_url('**/app/post/*');page.get_by_text('Diskusi alumni').wait_for()
 page.locator('form.reply-form textarea').fill('Komentar browser pertama');page.get_by_role('button',name='Kirim komentar (uji)').click();page.get_by_text('Komentar browser pertama',exact=True).wait_for()
 root=page.locator('article.comment').filter(has_text='Komentar browser pertama')
 root.locator('summary').click();root.locator('textarea').fill('Balasan browser pertama');root.get_by_role('button',name='Kirim balasan (uji)').click()
 page.get_by_text('Balasan browser pertama',exact=True).wait_for()
 assert page.locator('article.comment article.thread-reply').filter(has_text='Balasan browser pertama').count()==1
 child=page.locator('article.thread-reply').filter(has_text='Balasan browser pertama');child.locator('summary').click()
 child.locator('textarea').fill('Balasan lanjutan 😀');child.get_by_role('button',name='Kirim balasan (uji)').click()
 page.get_by_text('Balasan lanjutan 😀',exact=True).wait_for()
 assert page.locator('article.comment article.thread-reply article.thread-reply').filter(has_text='Balasan lanjutan 😀').count()==1
 page.get_by_role('button',name='♡ Suka · 0').click();page.get_by_role('button',name='♥ Disukai · 1').wait_for()
 page.get_by_role('button',name='Simpan',exact=True).click();page.get_by_role('button',name='Tersimpan',exact=True).wait_for()
 page.get_by_role('button',name='♥ Disukai · 1').click();page.get_by_role('button',name='♡ Suka · 0').wait_for()
 page.get_by_role('button',name='Tersimpan',exact=True).click();page.get_by_role('button',name='Simpan',exact=True).wait_for()
 assert not errors,errors
 page.screenshot(path=str(out/'discussion.png'),full_page=True)
 print(json.dumps({'mobile_viewport':True,'private_default':True,'terms_prompt_preserves_draft':True,'new_post_visible':True,'comment_and_two_nested_replies':True,'like_and_bookmark_roundtrip':True,'errors':errors}))
 b.close()
