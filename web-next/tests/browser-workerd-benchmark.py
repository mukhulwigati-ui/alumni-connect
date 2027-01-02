from playwright.sync_api import sync_playwright
from urllib.request import build_opener, ProxyHandler
import json,time,os,statistics
ORIGIN='http://127.0.0.1:4312'
STATS='http://127.0.0.1:4313/metrics'
opener=build_opener(ProxyHandler({}))
def snapshot():
 with opener.open(STATS,timeout=5) as r:return json.load(r)
def delta(a,b):
 x,y=a['outbound'],b['outbound'];keys=['calls','requestBytes','responseBytes','denied']
 return {**{k:y[k]-x[k] for k in keys},'rpc_paths':{k:v-x['paths'].get(k,0) for k,v in y['paths'].items() if v!=x['paths'].get(k,0)},'R2_reads':b['fixture'].get('bucket.get',0)-a['fixture'].get('bucket.get',0),'Storage_reads':b['fixture'].get('storage.get',0)-a['fixture'].get('storage.get',0)}
with sync_playwright() as p:
 browser=p.chromium.launch(executable_path=os.environ.get('CHROMIUM_PATH','/tmp/chromium'),headless=True,args=['--no-sandbox','--disable-dev-shm-usage','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'])
 results=[]
 for trial in range(3):
  ctx=browser.new_context(viewport={'width':390,'height':844},device_scale_factor=2,is_mobile=True,has_touch=True)
  page=ctx.new_page();errors=[];external=[];page.on('pageerror',lambda e:errors.append(str(e)));page.on('request',lambda r:external.append(r.url) if not r.url.startswith(ORIGIN+'/') else None)
  cdp=ctx.new_cdp_session(page);cdp.send('Network.enable')
  # Same mobile profile for every journey. Explicit resource throttling;
  # no measurement tricks or external network of any kind.
  cdp.send('Emulation.setCPUThrottlingRate',{'rate':4})
  cdp.send('Network.emulateNetworkConditions',{'offline':False,'latency':75,'downloadThroughput':200000,'uploadThroughput':100000,'connectionType':'cellular4g'})
  req={};responses={};finished={};events=[]
  def req_fn(e):req[e['requestId']]=e['request']['url']
  def response_fn(e):
   r=e['response'];h={k.lower():v for k,v in r.get('headers',{}).items()}
   responses[e['requestId']]=(r['url'],r['status'],h.get('x-fam-stage-worker')=='1',r.get('fromDiskCache',False),r.get('fromServiceWorker',False),h.get('cache-control'))
  def finish_fn(e):finished[e['requestId']]=e['encodedDataLength']
  cdp.on('Network.requestWillBeSent',req_fn);cdp.on('Network.responseReceived',response_fn);cdp.on('Network.loadingFinished',finish_fn)
  page.on('response',lambda r:events.append((r.url,r.status,r.headers.get('x-fam-stage-worker','')=='1',r.headers.get('cache-control',''))))
  def measure(label,action,ready,settle=400,paint=False):
   before=snapshot();req.clear();responses.clear();finished.clear();events.clear();t=time.monotonic()
   action();ready();ready_ms=(time.monotonic()-t)*1000
   page.wait_for_timeout(settle)
   after=snapshot();record={'step':label,'ready_ms':round(ready_ms),'wire_bytes':sum(finished.values()),'http_requests':len(events),'worker_responses':sum(1 for x in events if x[2]),'static_responses':sum(1 for x in events if '/_app/immutable/' in x[0] and not x[2]),'static_worker_responses':sum(1 for x in events if '/_app/immutable/' in x[0] and x[2]),'upstream':delta(before,after),'errors':sum(1 for x in events if x[1]>=400)}
   if paint:record['paint_ms']=page.evaluate("performance.getEntriesByType('paint').map(x=>[x.name,Math.round(x.startTime)])")
   return record
  def go(path):page.goto(ORIGIN+path,wait_until='domcontentloaded')
  result=[]
  result.append(measure('login_cold',lambda:go('/'),lambda:page.locator('[name=email]').fill(''),settle=1500,paint=True))
  def login():
   page.locator('[name=email]').fill('friend@example.invalid');page.locator('[name=password]').fill('synthetic-only');page.get_by_role('button',name='Masuk (uji)').click()
  result.append(measure('feed_after_login',login,lambda:page.get_by_text('Data khusus pengujian Amin (uji)',exact=True).wait_for(),settle=1200))
  def scroll():
   first=page.locator('article.post[data-post-id]').filter(has_text='Data khusus pengujian Amin (uji)').first
   first.evaluate("el => el.scrollIntoView({block:'center'})")
  def photo_ready():
   first=page.locator('article.post[data-post-id]').filter(has_text='Data khusus pengujian Amin (uji)').first
   first.locator('img').first.wait_for()
   page.wait_for_function("()=>[...document.querySelectorAll('article.post img')].some(i=>i.complete&&i.naturalWidth>0)")
  result.append(measure('feed_scroll_photo',scroll,photo_ready,settle=7000))
  result[-1]['decoded_photos']=page.evaluate("()=>[...document.querySelectorAll('article.post img')].filter(i=>i.complete&&i.naturalWidth>0).length")
  def profile_ready():page.get_by_role('heading',name='Amin (uji)').wait_for()
  result.append(measure('profile_cold',lambda:go('/profile/00000000-0000-4000-8000-000000000011'),profile_ready,settle=1600))
  result[-1]['decoded_profile_images']=page.evaluate("()=>[...document.querySelectorAll('.profile-hero img')].filter(i=>i.complete&&i.naturalWidth>0).length")
  result.append(measure('inbox_cold',lambda:go('/inbox'),lambda:page.get_by_role('heading',name='Obrolan').wait_for(),settle=800))
  result.append(measure('inbox_thread_cold',lambda:go('/inbox/00000000-0000-4000-8000-000000000011'),lambda:page.get_by_text('Pesan benchmark sintetis',exact=True).wait_for(),settle=1000))
  result.append(measure('feed_repeat',lambda:go('/feed'),lambda:page.get_by_text('Data khusus pengujian Amin (uji)',exact=True).wait_for(),settle=1200))
  result.append(measure('profile_repeat',lambda:go('/profile/00000000-0000-4000-8000-000000000011'),profile_ready,settle=1200))
  result.append(measure('inbox_repeat',lambda:go('/inbox'),lambda:page.get_by_role('heading',name='Obrolan').wait_for(),settle=800))
  result.append(measure('inbox_thread_repeat',lambda:go('/inbox/00000000-0000-4000-8000-000000000011'),lambda:page.get_by_text('Pesan benchmark sintetis',exact=True).wait_for(),settle=800))
  go('/feed');page.get_by_role('button',name='Keluar').click();page.wait_for_url(ORIGIN+'/')
  result.append(measure('login_repeat',lambda:go('/'),lambda:page.locator('[name=email]').fill(''),settle=800,paint=True))
  assert not errors,errors
  assert not external,external
  assert all(row['upstream']['denied']==0 and row['static_worker_responses']==0 for row in result),result
  # HTTP private status includes no real domain, no authenticated upstream on login page.
  assert result[0]['upstream']['calls']==0
  results.append(result);ctx.close()
 browser.close()
 summary={}
 for step in [r['step'] for r in results[0]]:
  rows=[next(r for r in trial if r['step']==step) for trial in results]
  summary[step]={k:round(statistics.median([r[k] for r in rows])) for k in ['ready_ms','wire_bytes','http_requests','worker_responses','static_responses','errors']}
  summary[step]['upstream']={k:round(statistics.median([r['upstream'][k] for r in rows])) for k in ['calls','requestBytes','responseBytes','R2_reads','Storage_reads','denied']}
  if 'decoded_photos' in rows[0]:summary[step]['decoded_photos']=min(r['decoded_photos'] for r in rows)
  if 'decoded_profile_images' in rows[0]:summary[step]['decoded_profile_images']=min(r['decoded_profile_images'] for r in rows)
 print(json.dumps({'mode':'local workerd, 390x844, CPU4x, 1.6Mbps down,75ms latency','trials':results,'median':summary},indent=2))
