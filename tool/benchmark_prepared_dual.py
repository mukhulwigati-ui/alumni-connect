"""Prepared dual-target release experiment, with actual gzip/Brotli on loopback.

Both versions are synthetic-account builds. No production API is contacted.
"""
import argparse
import gzip
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import mimetypes
from pathlib import Path
import re
import shutil
import tempfile
import threading
import time
import traceback
from urllib.parse import unquote, urlsplit
import brotli
from playwright.sync_api import sync_playwright
from web_release_assets import retain
from synthetic_member_inbox_probe import probe as member_probe
from benchmark_web_renderer import lighthouse


COMPRESS={".js",".mjs",".wasm",".html",".css",".json",".txt",".bin",".otf",".ttf"}
def payloads(root, encoding):
    result={}
    for path in root.rglob("*"):
        if not path.is_file(): continue
        name="/"+str(path.relative_to(root))
        raw=path.read_bytes()
        mime={".wasm":"application/wasm",".mjs":"text/javascript"}.get(path.suffix,mimetypes.guess_type(path)[0] or "application/octet-stream")
        compressed=None
        if path.suffix in COMPRESS and len(raw)>256:
            compressed=brotli.compress(raw,quality=5) if encoding=="br" else gzip.compress(raw,compresslevel=6,mtime=0)
        result[name]=(raw,compressed,mime)
    return result

def serve(root, encoding):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self,*args): pass
        def do_HEAD(self): self.respond(False)
        def do_GET(self): self.respond(True)
        def respond(self,body):
            path=unquote(urlsplit(self.path).path)
            if path.endswith("/"): path+="index.html"
            entry=self.server.files.get(path)
            if entry is None:
                self.send_error(404)
                return
            raw,encoded,mime=entry
            accepted=self.headers.get("Accept-Encoding","")
            use=encoded is not None and self.server.encoding in accepted
            data=encoded if use else raw
            self.send_response(200)
            self.send_header("Content-Type",mime)
            self.send_header("Vary","Accept-Encoding")
            self.send_header("Cache-Control","no-cache" if path.endswith("/index.html") or path=="/release.json" else "public,max-age=600")
            if use: self.send_header("Content-Encoding",self.server.encoding)
            self.send_header("Content-Length",str(len(data)))
            self.end_headers()
            if body:
                try: self.wfile.write(data)
                except BrokenPipeError: pass
    httpd=ThreadingHTTPServer(("127.0.0.1",0),Handler)
    httpd.files=payloads(root,encoding)
    httpd.encoding=encoding
    threading.Thread(target=httpd.serve_forever,daemon=True).start()
    return httpd,f"http://127.0.0.1:{httpd.server_port}/"

def new_page(p,chrome,desktop=False):
    browser=p.chromium.launch(executable_path=chrome,args=["--no-sandbox"])
    ctx=browser.new_context(viewport={"width":1440 if desktop else 390,"height":900 if desktop else 844},
        device_scale_factor=1 if desktop else 2,is_mobile=not desktop,has_touch=not desktop,service_workers="block")
    page=ctx.new_page()
    page.route("https://*.supabase.co/**",lambda r:r.abort())
    page.route("https://fam-media-api.mukhulwigati.workers.dev/**",lambda r:r.abort())
    page.route("https://media.example.invalid/**",lambda r:r.abort())
    cdp=ctx.new_cdp_session(page)
    cdp.send("Network.enable")
    cdp.send("Network.emulateNetworkConditions",{"offline":False,"latency":40 if desktop else 150,
        "downloadThroughput":1024*1024 if desktop else 200*1024,"uploadThroughput":300*1024 if desktop else 75*1024})
    cdp.send("Emulation.setCPUThrottlingRate",{"rate":1 if desktop else 4})
    return browser,page,cdp

def signed_out(p,chrome,url,manifest,wasm,encoding,desktop=False):
    browser,page,cdp=new_page(p,chrome,desktop)
    try:
        requests={};encoded={};response_encoding={};errors=[]
        page.on("pageerror",lambda error:errors.append(str(error)))
        cdp.on("Network.requestWillBeSent",lambda e:requests.update({e["requestId"]:e["request"]["url"]}))
        cdp.on("Network.loadingFinished",lambda e:encoded.update({e["requestId"]:e["encodedDataLength"]}))
        cdp.on("Network.responseReceived",lambda e:response_encoding.update({e["requestId"]:
            next((v for k,v in e["response"]["headers"].items() if k.lower()=="content-encoding"),"identity")}))
        page.goto(url+"?app=web",wait_until="domcontentloaded",timeout=60000)
        page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length===1",timeout=90000)
        page.wait_for_function("performance.getEntriesByType('resource').some(x=>x.name.endsWith('/assets/assets/images/fam_logo_ui.png'))",timeout=30000)
        info=page.evaluate("""() => ({first_frame:performance.getEntriesByName('fam_flutter_first_frame')[0].startTime,
          visible:!!document.querySelector('flutter-view,flt-glass-pane')&&!document.getElementById('fam-app-loading')})""")
        assert info["visible"] and not errors, errors
        print("PREPARED_VISIBLE_FRAME_BEFORE_INPUT",json.dumps({**info,"desktop":desktop,"backend":"wasm" if wasm else "js","encoding":encoding}),flush=True)
        chosen=manifest["wasm"] if wasm else manifest["main"]
        selected=[i for i,u in requests.items() if u==url+chosen]
        assert selected and any(response_encoding.get(i)==encoding for i in selected),"No real compressed selected runtime"
        other=manifest.get("main") if wasm else manifest.get("wasm")
        assert not other or not any(u==url+other for u in requests.values()), "Both runtime targets requested"
        assert url+manifest.get("asset_base","")+"assets/FontManifest.json" in requests.values()
        assert not any("supabase.co/" in u for u in requests.values())
        # Exercise a real rendered input on both viewport sizes, not just a canvas.
        placeholders=page.locator("flt-semantics-placeholder")
        if placeholders.count():
            placeholders.first.evaluate("(e)=>e.click()")
        email=page.locator('[aria-label="Email"]').first
        email.wait_for(state="attached",timeout=15000)
        rect=email.bounding_box()
        assert rect and rect["width"]>0 and rect["height"]>0, "Email input not visible"
        started=time.perf_counter()
        page.mouse.click(rect["x"]+rect["width"]/2,rect["y"]+rect["height"]/2)
        # Actual desktop Flutter focus can be asynchronous. Wait for the editable
        # element created by the physical click before sending actual key events.
        # Never use fill()/script assignment because that would bypass user input.
        focused=page.locator("input:focus,textarea:focus,[contenteditable=true]:focus").first
        try:
            focused.wait_for(state="attached",timeout=5000)
        except Exception:
            print("PREPARED_INPUT_FOCUS_DIAGNOSTIC",json.dumps({
                "desktop":desktop,"backend":"wasm" if wasm else "js","rect":rect,
                "inputs":page.locator("input,textarea,[contenteditable=true]").evaluate_all("(fields)=>fields.map(f=>({tag:f.tagName,role:f.getAttribute('role'),label:f.getAttribute('aria-label'),focused:f.matches(':focus'),value:f.value??f.textContent}))"),
                "labels":page.locator("[aria-label]").evaluate_all("(fields)=>fields.map(f=>f.getAttribute('aria-label')).slice(0,80)")
            }),flush=True)
            raise AssertionError("Physical click did not focus the login input")
        page.keyboard.type("fixture@example.invalid",delay=25)
        observed=False
        for _ in range(30):
            observed=page.locator("input,textarea,[contenteditable=true]").evaluate_all("(fields)=>fields.some(f=>(f.value??f.textContent)==='fixture@example.invalid')")
            if observed: break
            page.wait_for_timeout(100)
        if not observed:
            print("PREPARED_INPUT_VALUE_DIAGNOSTIC",json.dumps({
                "desktop":desktop,"backend":"wasm" if wasm else "js",
                "inputs":page.locator("input,textarea,[contenteditable=true]").evaluate_all("(fields)=>fields.map(f=>({tag:f.tagName,role:f.getAttribute('role'),label:f.getAttribute('aria-label'),focused:f.matches(':focus'),value:f.value??f.textContent}))")
            }),flush=True)
            raise AssertionError("Actual physical keyboard did not enter synthetic login text")
        info["tapToInputMs"]=(time.perf_counter()-started)*1000
        info["firstUsableInputFromNavMs"]=page.evaluate("performance.now()")
        page.keyboard.press("Control+A")
        page.keyboard.press("Backspace")
        info.update({"encodedBytes":sum(encoded.values()),"encoding":encoding,"desktop":desktop,"backend":"wasm" if wasm else "js"})
        print("PREPARED_DUAL_REAL_FRAME",json.dumps(info),flush=True)
        return info
    finally:
        browser.close()

def fallback_copy(source, destination):
    shutil.copytree(source,destination)
    manifest=json.loads((destination/"release.json").read_text())
    bootstrap=destination/manifest["bootstrap"]
    content=bootstrap.read_text()
    expected=f'assetBase:"/{manifest["asset_base"]}"'
    assert content.count(expected)==1
    # Only in this local fixture: force official CanvasKit target while retaining assetBase and exact artifact paths.
    bootstrap.write_text(content.replace(expected,expected+',renderer:"canvaskit"'))
    return manifest

def replacement(p,chrome,old_root,new_root,temp):
    live=temp/"live";next_root=temp/"next";retired=temp/"retired"
    shutil.copytree(old_root,live)
    shutil.copytree(new_root,next_root)
    old=json.loads((live/"release.json").read_text())
    new=json.loads((next_root/"release.json").read_text())
    def previous_fetch(url,limit):
        data=(live/urlsplit(url).path.lstrip("/")).read_bytes()
        assert len(data)<=limit
        return data
    retain(next_root,new,fetch=previous_fetch)
    (next_root/"release.json").write_text(json.dumps(new))
    httpd,url=serve(live,"br")
    browser,page,_=new_page(p,chrome)
    try:
        page.goto(url+"?app=web",wait_until="domcontentloaded")
        page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length===1",timeout=90000)
        page.mouse.click(15,15)  # marks existing tab touched; do not forcibly reload
        live.rename(retired)
        next_root.rename(live)
        httpd.files=payloads(live,"br")
        # Existing tab stays in its original release and can still read exact old assets/code.
        for key in ("main","bootstrap"):
            path=old[key]
            digest=page.evaluate("""async path => {
              const response=await fetch('/'+path,{cache:'no-store'});
              if(!response.ok)throw Error('missing retained artifact');
              const hash=await crypto.subtle.digest('SHA-256',await response.arrayBuffer());
              return Array.from(new Uint8Array(hash),n=>n.toString(16).padStart(2,'0')).join('');
            }""",path)
            assert digest==old[key+"_sha256"]
        assert page.evaluate("document.querySelector('meta[name=fam-release]').content")==old["commit"]
        assert page.evaluate("!!document.querySelector('flutter-view,flt-glass-pane')")
        signed_out(p,chrome,url,new,True,"br")
        print("PREPARED_N_MINUS_1_OPEN_TAB_REPLACEMENT_OK",flush=True)
    finally:
        browser.close();httpd.shutdown()

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("js",type=Path);parser.add_argument("wasm",type=Path)
    args=parser.parse_args()
    chrome=shutil.which("google-chrome") or shutil.which("google-chrome-stable")
    assert chrome
    js=json.loads((args.js/"release.json").read_text())
    wasm=json.loads((args.wasm/"release.json").read_text())
    failures=[]
    def gate(label,callback):
        try:
            return callback()
        except Exception as exc:
            failures.append(label)
            print("PREPARED_GATE_FAILURE",label,repr(exc),flush=True)
            traceback.print_exc()
    with sync_playwright() as p,tempfile.TemporaryDirectory() as tmp:
        # All independent gates run even if one fails; final CI remains red.
        for encoding in ("br","gzip"):
            a,u=serve(args.js,encoding);b,v=serve(args.wasm,encoding)
            try:
                for index in range(2):
                    # Alternate order on the second run.
                    pairs=((u,js,False,"js"),(v,wasm,True,"wasm"))
                    if index: pairs=tuple(reversed(pairs))
                    for url,manifest,dual,label in pairs:
                        gate(f"{encoding} mobile {label} {index}",
                            lambda: signed_out(p,chrome,url,manifest,dual,encoding))
                        if encoding=="br":
                            data=gate(f"Lighthouse {label} {index}",
                                lambda: lighthouse(chrome,url,Path(tmp)/f"{label}-{index}.json"))
                            print("PREPARED_LIGHTHOUSE_"+label.upper(),index,json.dumps(data),flush=True)
                if encoding=="br":
                    gate("desktop JS",lambda:signed_out(p,chrome,u,js,False,encoding,desktop=True))
                    gate("desktop Wasm",lambda:signed_out(p,chrome,v,wasm,True,encoding,desktop=True))
                    data=gate("synthetic approved Inbox JS",lambda:member_probe(p,chrome,u,deferred=False))
                    print("PREPARED_SYNTHETIC_APPROVED_INBOX_JS",json.dumps(data),flush=True)
                    data=gate("synthetic approved Inbox Wasm",lambda:member_probe(p,chrome,v,deferred=False))
                    print("PREPARED_SYNTHETIC_APPROVED_INBOX_WASM",json.dumps(data),flush=True)
            finally:
                a.shutdown();b.shutdown()
        fallback=Path(tmp)/"fallback"
        manifest=fallback_copy(args.wasm,fallback)
        server,url=serve(fallback,"br")
        try: gate("dual CanvasKit fallback",lambda:signed_out(p,chrome,url,manifest,False,"br"))
        finally:server.shutdown()
        gate("old-tab replacement",lambda:replacement(p,chrome,args.js,args.wasm,Path(tmp)))
    if failures:
        raise RuntimeError("Unpassed independent prepared release gates: "+", ".join(failures))
if __name__=="__main__":main()
