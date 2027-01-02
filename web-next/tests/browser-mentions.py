from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  ctx=b.new_context(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
  page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('[name=email]').fill(email);page.locator('[name=password]').fill('synthetic-only')
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed');return page
 owner=login('approved@example.invalid')
 calls=[];owner.on('request',lambda r:calls.append(r.url) if '/api/mentions?' in r.url else None)
 editor=owner.locator('#post-text');editor.fill('Halo teman semua')
 editor.evaluate('(x)=>x.setSelectionRange(5,10)')
 owner.get_by_role('button',name='@ Sebut alumni').click()
 picker=owner.locator('.mention-picker');picker.get_by_role('textbox').fill('Ukasyah')
 assert not calls,calls
 picker.get_by_role('button',name='Cari',exact=True).click()
 result=picker.locator('.mention-result').filter(has_text='Ukasyah (uji)');result.wait_for()
 handle=result.inner_text().split('@')[-1].strip()
 result.click();expected='Halo @'+handle+'  semua'
 assert editor.input_value()==expected
 assert editor.evaluate('(x)=>x.selectionStart')==len('Halo @'+handle+' ')
 assert len(calls)==1,calls
 owner.get_by_role('button',name='Posting (uji)').click();owner.get_by_text('Setujui ketentuan layanan sebelum mengirim.',exact=False).wait_for()
 assert editor.input_value()==expected
 owner.locator('input[name=terms]').check();owner.get_by_role('button',name='Posting (uji)').click()
 post=owner.locator('article.post').filter(has_text=expected);post.wait_for()
 friend=login('friend@example.invalid');friend.goto(origin+'/notifications')
 friend.get_by_text('Amin (uji) menyebut Anda',exact=True).wait_for()
 post.get_by_role('link',name='Komentar dan balasan').click();owner.wait_for_url('**/app/post/*')
 reply=owner.locator('form.reply-form').first;reply.locator('textarea').fill('Balas')
 reply.get_by_role('button',name='@ Sebut alumni').click();picker=reply.locator('.mention-picker')
 picker.get_by_role('textbox').fill('Ukasyah');picker.get_by_role('button',name='Cari',exact=True).click()
 picker.locator('.mention-result').filter(has_text='Ukasyah').click()
 assert reply.locator('textarea').input_value()=='Balas @'+handle+' '
 assert not errors,errors
 print('Actual Chromium: explicit bounded lookup, preserve selection and draft, genuine mention notification, reply picker, zero JS errors.')
 b.close()
