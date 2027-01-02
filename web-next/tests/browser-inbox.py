from playwright.sync_api import sync_playwright,expect
import os,json
from pathlib import Path
origin=os.environ.get("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.environ.get("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
chromium=os.environ.get("CHROMIUM_PATH")
aid='00000000-0000-4000-8000-000000000011'
bid='00000000-0000-4000-8000-000000000015'
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=chromium,headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 def login(email):
  ctx=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True)
  page=ctx.new_page();page.on('pageerror',lambda e:errors.append(str(e)))
  page.goto(origin+'/');page.locator('input[name=email]').fill(email);page.locator('input[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');return page
 a=login('approved@example.invalid');a.goto(origin+'/profile/'+bid);a.get_by_role('link',name='Kirim pesan').click();a.wait_for_url('**/inbox/'+bid)
 a.locator('#chat-body').fill('Pesan browser pertama');a.get_by_role('button',name='Kirim (uji)').click();a.get_by_text('Setujui ketentuan layanan sebelum mengirim.').wait_for()
 assert a.locator('#chat-body').input_value()=='Pesan browser pertama';a.locator('input[name=terms]').check();a.get_by_role('button',name='Kirim (uji)').click();a.get_by_text('Pesan browser pertama',exact=True).wait_for()
 a.get_by_role('button',name='😊',exact=True).click();a.get_by_role('button',name='Kirim (uji)').click();expect(a.locator('.message-bubble.emoji-only')).to_have_count(1)
 peer=login('friend@example.invalid');peer.get_by_role('link',name='Inbox',exact=True).click();peer.get_by_text('2 pesan belum dibaca',exact=True).wait_for()
 peer.locator('.thread-link').filter(has_text='Amin (uji)').click();peer.wait_for_url('**/inbox/'+aid);peer.get_by_text('Pesan ditandai dibaca.',exact=True).wait_for()
 msg=peer.locator('.message').filter(has_text='Pesan browser pertama');msg.locator('summary').click();assert msg.get_by_role('button',name='Hapus untuk semua').count()==0
 msg.locator('form').filter(has_text='Hapus untuk saya').locator('input[name=confirm]').check();msg.get_by_role('button',name='Hapus untuk saya').click();expect(peer.get_by_text('Pesan browser pertama',exact=True)).to_have_count(0)
 a.reload();a.get_by_text('Pesan browser pertama',exact=True).wait_for()
 emoji=a.locator('.message').filter(has=a.locator('.emoji-only'));emoji.locator('summary').click();emoji.locator('form').filter(has_text='Hapus untuk semua').locator('input[name=confirm]').check();emoji.get_by_role('button',name='Hapus untuk semua').click();a.get_by_text('Pesan telah dihapus',exact=True).wait_for()
 peer.reload();peer.get_by_text('Pesan telah dihapus',exact=True).wait_for()
 peer.screenshot(path=str(out/'inbox.png'),full_page=True)
 peer.get_by_text('Pengaturan percakapan',exact=True).click();peer.locator('.block-tools input[name=confirm]').check();peer.get_by_role('button',name='Blokir',exact=True).click();peer.get_by_role('heading',name='Blokir dan mute').wait_for()
 a.goto(origin+'/inbox/'+bid);expect(a.get_by_text('Obrolan tidak tersedia',exact=True)).to_be_visible()
 peer.get_by_role('button',name='Buka blokir').click();peer.get_by_text('Belum ada preferensi.',exact=True).wait_for()
 a.goto(origin+'/inbox/'+bid);a.get_by_text('Pesan browser pertama',exact=True).wait_for()
 assert not errors,errors
 print(json.dumps({'mobile_room':True,'terms_draft':True,'emoji_only_no_balloon':True,'unread_auto_ack':True,'delete_self_sender_retains':True,'delete_all_tombstone':True,'block_unblock':True,'errors':errors}))
 b.close()
