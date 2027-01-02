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
 form=a.locator('.composer');form.locator('textarea').fill('Polling browser tempat reuni')
 form.get_by_text('Buat polling (opsional)',exact=True).click();form.locator('input[name=option1]').fill('Jepara');form.locator('input[name=option2]').fill('Banyumas')
 form.get_by_role('button',name='Posting (uji)').click();a.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 form.locator('input[name=terms]').check();assert form.locator('input[name=option1]').input_value()=='Jepara';form.get_by_role('button',name='Posting (uji)').click()
 card=a.locator('article.post').filter(has_text='Polling browser tempat reuni');card.wait_for()
 id=card.get_attribute('data-post-id')
 friend=login('friend@example.invalid');fcard=friend.locator('article.post').filter(has_text='Polling browser tempat reuni');
 fcard.get_by_role('button',name='Suka',exact=True).click();fcard.get_by_role('button',name='Batalkan suka',exact=True).wait_for();
 fcard.get_by_role('button',name='Simpan',exact=True).click();fcard.get_by_role('button',name='Tersimpan',exact=True).wait_for();
 fcard.get_by_role('button',name='Banyumas',exact=True).click();fcard.get_by_text('100%',exact=True).wait_for();assert '/feed' in friend.url
 friend.screenshot(path=str(out/'poll.png'),full_page=False)
 friend.goto(origin+'/app/post/'+id);friend.get_by_text('100%',exact=True).wait_for()
 share=friend.locator('#post-options details').filter(has_text='Repost atau kutip');share.locator('summary').click();share.get_by_role('button',name='Repost',exact=True).click()
 share.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for();share.locator('form').first.locator('input[name=terms]').check();share.get_by_role('button',name='Repost',exact=True).click()
 friend.get_by_text('Memposting ulang',exact=True).wait_for();friend.locator('.original-card').get_by_text('Polling browser tempat reuni',exact=True).wait_for()
 repost_url=friend.url
 friend.goto(origin+'/app/post/'+id);share=friend.locator('#post-options details').filter(has_text='Repost atau kutip');share.locator('summary').click();share.locator('textarea').fill('Kutipan browser');share.get_by_role('button',name='Kutip postingan',exact=True).click();friend.get_by_text('Kutipan browser',exact=True).wait_for();friend.locator('.original-card').get_by_text('Polling browser tempat reuni',exact=True).wait_for()
 blocked=login('second@example.invalid');blocked.goto(repost_url);blocked.get_by_text('Postingan asli tidak tersedia.',exact=True).wait_for();assert blocked.get_by_text('Polling browser tempat reuni',exact=True).count()==0
 a.goto(origin+'/app/post/'+id);delete=a.locator('#post-options details').filter(has_text='Hapus postingan');delete.locator('summary').click();delete.locator('input[name=confirm]').check();delete.get_by_role('button',name='Hapus postingan',exact=True).click();a.wait_for_url('**/feed')
 friend.goto(repost_url);friend.get_by_text('Postingan asli tidak tersedia.',exact=True).wait_for()
 friend.screenshot(path=str(out/'original-unavailable.png'),full_page=False)
 assert not errors,errors
 print(json.dumps({'actual_poll_creation':True,'one_vote_feed_results':True,'feed_like_bookmark':True,'repost_and_quote':True,'blocked_original_hidden':True,'deleted_original_tombstone':True,'errors':errors}))
 b.close()
