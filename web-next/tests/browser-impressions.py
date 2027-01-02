from playwright.sync_api import sync_playwright
import os
origin=os.environ.get('FAM_PREVIEW_ORIGIN','http://127.0.0.1:4312')
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 errors=[]
 page=b.new_page(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
 page.on('pageerror',lambda e:errors.append(str(e)))
 page.goto(origin+'/');page.locator('[name=email]').fill('directory0@example.invalid');page.locator('[name=password]').fill('synthetic-only')
 with page.expect_response(lambda r:r.url==origin+'/api/views' and r.request.method=='POST', timeout=25000) as observed:
  page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url(origin+'/feed')
  page.locator('article[data-post-id]').first.evaluate("el => el.scrollIntoView({block:'center'})")
 r=observed.value;assert r.status==200,r.status
 ids=r.request.post_data_json['ids'];rows=r.json()['rows'];assert 1<=len(ids)<=20 and rows
 row=rows[0];pid=row['id'];assert pid in ids and row['views']==1
 card=page.locator('article[data-post-id="'+pid+'"]')
 card.get_by_text('1 tayangan',exact=True).wait_for()
 page.reload();card.get_by_text('1 tayangan',exact=True).wait_for();card.evaluate("el => el.scrollIntoView({block:'center'})")
 page.wait_for_timeout(7000)
 assert card.get_by_text('1 tayangan',exact=True).count()==1
 assert not errors,errors
 print('Actual Chromium: visible feed impression sent as bounded POST; daily reload remains one view; no JS errors.')
 b.close()
