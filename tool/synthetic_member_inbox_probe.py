"""Actual compiled web Inbox timing against a wholly synthetic approved session."""
from base64 import urlsafe_b64encode
from datetime import datetime, timezone
import json
import time
from urllib.parse import urlsplit

UID="20000000-0000-4000-8000-000000000001"
SCHOOL="7612b62c-9db4-46a8-8fb2-77be080e25d1"
HOST="https://synthetic.example.invalid"

def session():
    now=datetime.now(timezone.utc)
    exp=int(now.timestamp())+3600
    def b64(value):
        return urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip("=")
    token=b64({"alg":"HS256"})+"."+b64({"sub":UID,"exp":exp,"aud":"authenticated"})+".synthetic"
    user={"id":UID,"aud":"authenticated","role":"authenticated","email":"fixture@example.invalid",
          "created_at":now.isoformat(),"app_metadata":{},"user_metadata":{}}
    return {"access_token":token,"refresh_token":"synthetic-refresh",
            "token_type":"bearer","expires_in":3600,"expires_at":exp,"user":user}

def probe(p, chrome, origin, deferred):
    browser=p.chromium.launch(executable_path=chrome,args=["--no-sandbox"])
    try:
        ctx=browser.new_context(viewport={"width":390,"height":844},device_scale_factor=2,
            is_mobile=True, has_touch=True,service_workers="block")
        page=ctx.new_page()
        fake=session()
        # Supabase Flutter 2.10.3 uses this exact browser-only localStorage key.
        # Origin is ephemeral localhost, token cannot authenticate anywhere.
        page.add_init_script("localStorage.setItem('sb-synthetic-auth-token', "+
            json.dumps(json.dumps(fake))+");")
        requests=[];rpc=[];errors=[]
        page.on("request",lambda r:requests.append(r.url))
        page.on("pageerror",lambda e:errors.append(str(e)))
        page.route("https://*.supabase.co/**",lambda r:r.abort())
        page.route("https://fam-media-api.mukhulwigati.workers.dev/**",lambda r:r.abort())
        page.route("https://media.example.invalid/**",lambda r:r.abort())
        member={"user_id":UID,"school_id":SCHOOL,"display_name":"Synthetic Alumni",
                "status":"approved","mention_handle":"synthetic","city":"Jepara","profession":"Fixture"}
        def response(route):
            headers={"access-control-allow-origin":route.request.headers.get("origin",origin.rstrip("/")),
                     "access-control-allow-methods":"GET,POST,OPTIONS",
                     "access-control-allow-headers":"authorization,apikey,content-type,x-client-info,prefer,range,range-unit,accept-profile,content-profile",
                     "access-control-allow-credentials":"true","content-type":"application/json"}
            if route.request.method=="OPTIONS":
                route.fulfill(status=204,headers=headers,body="")
                return
            path=urlsplit(route.request.url).path
            rpc.append(path)
            if path=="/auth/v1/user": value=fake["user"]
            elif path=="/auth/v1/token": value=fake
            elif path=="/rest/v1/schools": value=[{"id":SCHOOL,"name":"FAM"}]
            elif path=="/rest/v1/memberships": value=[member]
            elif path in ("/rest/v1/rpc/fam_quota_mode","/rest/v1/rpc/fam_media_quota_mode",
                          "/rest/v1/rpc/fam_dm_unread"): value=0
            elif path=="/rest/v1/rpc/fam_management_role": value=None
            elif path=="/rest/v1/rpc/fam_dm_threads":
                # Same deterministic synthetic roundtrip for each cold/warm tap.
                time.sleep(.15);value=[]
            elif path.startswith("/rest/v1/rpc/"):
                value=[]
            else: value=[]
            route.fulfill(status=200,headers=headers,body=json.dumps(value))
        page.route(HOST+"/**",response)
        cdp=ctx.new_cdp_session(page)
        cdp.send("Network.enable")
        cdp.send("Network.emulateNetworkConditions",{"offline":False,"latency":150,
            "downloadThroughput":200*1024,"uploadThroughput":75*1024})
        cdp.send("Emulation.setCPUThrottlingRate",{"rate":4})
        page.goto(origin+"?app=web",wait_until="domcontentloaded",timeout=60000)
        page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length===1",timeout=90000)
        # Enable browser accessibility via Flutter's actual semantics affordance.
        # This gives the canvas UI real labels rather than guessing click timing.
        placeholders=page.locator("flt-semantics-placeholder")
        if placeholders.count():
            placeholders.first.evaluate("(e)=>e.click()")
        nav=page.locator('[aria-label*="Inbox"]').last
        empty=page.locator('[aria-label*="Belum ada percakapan"]').first
        try:
            nav.wait_for(state="attached",timeout=90000)
        except Exception:
            print("SYNTHETIC_MEMBER_DIAGNOSTIC",json.dumps({
                "rpcPaths":rpc,"errors":errors,
                "labels":page.locator("[aria-label]").evaluate_all("(nodes)=>nodes.map(n=>n.getAttribute('aria-label')).slice(0,80)"),
                "sessionPresent":page.evaluate("localStorage.getItem('sb-synthetic-auth-token')!==null")
            }),flush=True)
            raise
        assert any(path=="/rest/v1/memberships" for path in rpc), "Approved fixture did not load"
        labels=page.locator("[aria-label]").evaluate_all("(nodes)=>nodes.map(n=>n.getAttribute('aria-label'))")
        assert not any("Super Admin Center" in label for label in labels if label), "Ordinary approved user exposed admin entry"
        print("SYNTHETIC_APPROVED_SESSION_READY",json.dumps({"membershipReads":rpc.count("/rest/v1/memberships"),"ordinaryUser":True,"inboxNav":True}),flush=True)
        assert not any("supabase.co/" in url for url in requests), "Real production API request"
        assert not any(url.endswith(".part.js") for url in requests), "Module preloaded before user action"
        result={}
        def tap_inbox(label):
            rect=nav.bounding_box()
            assert rect and rect["width"]>0 and rect["height"]>0, "Inbox nav not visible"
            previous=len([url for url in requests if url.endswith(".part.js")])
            calls_before=rpc.count("/rest/v1/rpc/fam_dm_threads")
            started=time.perf_counter()
            page.mouse.click(rect["x"]+rect["width"]/2,rect["y"]+rect["height"]/2)
            empty.wait_for(state="attached",timeout=25000)
            page.evaluate("() => new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))")
            delta=len([url for url in requests if url.endswith(".part.js")])-previous
            result[label]={"tapToVisibleInboxMs":(time.perf_counter()-started)*1000,
                           "deferredRequests":delta,
                           "threadReads":rpc.count("/rest/v1/rpc/fam_dm_threads")-calls_before}
            assert result[label]["threadReads"]==1, "Unexpected or duplicate thread reads"
            if label=="cold":
                assert bool(delta)==deferred, "Actual module request differs from expectation"
            else:
                assert delta==0, "Already loaded module fetched again"
        tap_inbox("cold")
        # This is the same visible AppBar back affordance used by the original page.
        page.mouse.click(25,28)
        empty.wait_for(state="detached",timeout=10000)
        nav.wait_for(state="attached",timeout=10000)
        tap_inbox("warm")
        assert not errors, errors
        return result
    finally:
        browser.close()

