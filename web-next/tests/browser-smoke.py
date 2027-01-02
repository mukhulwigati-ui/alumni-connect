from playwright.sync_api import sync_playwright
import time, json, os
from pathlib import Path
origin=os.environ.get("FAM_PREVIEW_ORIGIN","http://127.0.0.1:4312")
out=Path(os.environ.get("FAM_PREVIEW_ARTIFACTS","/tmp/famedia-svelte-artifacts"));out.mkdir(parents=True,exist_ok=True)
chromium=os.environ.get("CHROMIUM_PATH")
with sync_playwright() as p:
 b=p.chromium.launch(executable_path=chromium,headless=True,args=['--no-sandbox','--disable-dev-shm-usage'])
 metrics=[]
 for i in range(3):
  ctx=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True)
  page=ctx.new_page(); errs=[]; page.on('pageerror',lambda e:errs.append(str(e)))
  cdp=ctx.new_cdp_session(page);cdp.send('Network.enable');cdp.send('Network.setCacheDisabled',{'cacheDisabled':True})
  sizes=[];cdp.on('Network.loadingFinished',lambda x:sizes.append(x['encodedDataLength']))
  t=time.monotonic();page.goto(origin+'/',wait_until='networkidle');page.locator('input[name=email]').wait_for();ready=time.monotonic()-t
  paint=page.evaluate("performance.getEntriesByType('paint').map(x=>[x.name,x.startTime])")
  initial=sum(sizes);page.locator('input[name=email]').fill('approved@example.invalid');page.locator('input[name=password]').fill('synthetic-only')
  t=time.monotonic();page.get_by_role('button',name='Masuk (uji)').click();page.wait_for_url('**/feed');page.get_by_text('Data khusus pengujian Amin (uji)').wait_for();feed=time.monotonic()-t
  page.screenshot(path=str(out/f'feed-{i}.png'))
  assert not errs,errs
  metrics.append({'ready_seconds_including_networkidle':ready,'paint_ms':paint,'login_feed_seconds':feed,'initial_wire_bytes':initial,'errors':errs})
  page.get_by_role('button',name='Keluar').click();page.wait_for_url(origin+'/');page.locator('input[name=email]').wait_for()
  if i==0:page.screenshot(path=str(out/'login.png'))
  ctx.close()
 b.close()
 print(json.dumps(metrics,indent=2))
