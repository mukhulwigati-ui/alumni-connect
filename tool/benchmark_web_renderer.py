"""Controlled local mobile renderer comparison; no production data/API access."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import threading
from playwright.sync_api import sync_playwright

class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, format, *args): pass

def serve(root):
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), partial(Quiet, directory=root))
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd, f"http://127.0.0.1:{httpd.server_port}/"

def cold_renderer(p, chrome, origin, mode):
    # Each navigation has a new process/context; no inherited HTTP cache/storage.
    browser=p.chromium.launch(executable_path=chrome, args=["--no-sandbox"])
    context=browser.new_context(viewport={"width":390,"height":844},device_scale_factor=2,
        is_mobile=True,has_touch=True,service_workers="block")
    page=context.new_page()
    requests=[]; errors=[]
    page.on("request",lambda request: requests.append(request.url))
    page.on("pageerror",lambda error: errors.append(str(error)))
    page.route("https://*.supabase.co/**", lambda route: route.abort())
    page.route("https://fam-media-api.mukhulwigati.workers.dev/**", lambda route: route.abort())
    # Actual comparable mobile startup, not simulated splash timing only.
    cdp=context.new_cdp_session(page)
    cdp.send("Network.enable")
    cdp.send("Network.emulateNetworkConditions",{"offline":False,"latency":150,
        "downloadThroughput":200*1024,"uploadThroughput":75*1024})
    cdp.send("Emulation.setCPUThrottlingRate",{"rate":4})
    encoded={}; urls={}
    cdp.on("Network.requestWillBeSent",lambda event: urls.update({event["requestId"]:event["request"]["url"]}))
    cdp.on("Network.loadingFinished",lambda event: encoded.update({event["requestId"]:event["encodedDataLength"]}))
    page.goto(origin+"?app=web", wait_until="domcontentloaded",timeout=60000)
    page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length===1", timeout=90000)
    page.wait_for_function("performance.getEntriesByType('resource').some(x=>x.name.endsWith('/assets/assets/images/fam_logo_ui.png'))",timeout=30000)
    data=page.evaluate("""() => ({
        firstFrame: performance.getEntriesByName('fam_flutter_first_frame')[0].startTime,
        visible: !!document.querySelector('flutter-view,flt-glass-pane') &&
          !document.getElementById('fam-app-loading'),
        fcp: performance.getEntriesByName('first-contentful-paint')[0]?.startTime,
        resourceBytes: performance.getEntriesByType('resource').reduce((s,v)=>s+v.transferSize,0)
    })""")
    assert data["visible"] and not errors, errors
    assert not any("supabase.co/" in url for url in requests)
    data["cdpEncodedBytes"]=sum(encoded.values())
    data["rendererRequests"]={urls[i]:n for i,n in encoded.items() if i in urls and
        ("main.dart." in urls[i] or "canvaskit" in urls[i] or "skwasm" in urls[i])}
    data["actualWasm"]=any("main.dart.wasm" in url for url in requests)
    data["actualJs"]=any("main.dart.js" in url for url in requests)
    if mode=="wasm":
        assert data["actualWasm"], "Browser selected fallback rather than Wasm"
    else:
        assert data["actualJs"] and not data["actualWasm"], "Expected CanvasKit dart2js fallback"
    browser.close()
    return data

def lighthouse(chrome, origin, output):
    args=["npx","--yes","lighthouse@12.8.2",origin+"?app=web",
        "--only-categories=performance","--output=json",f"--output-path={output}",
        "--chrome-flags=--headless --no-sandbox --disable-dev-shm-usage",
        "--quiet","--max-wait-for-load=45000"]
    import os
    env={**os.environ,"CHROME_PATH":chrome}
    subprocess.run(args,check=True,timeout=150,env=env)
    report=json.loads(output.read_text())
    performance=report.get("categories",{}).get("performance",{}).get("score")
    data={"score":performance*100 if isinstance(performance,(int,float)) else None,
          "runtimeError":report.get("runtimeError"),"runWarnings":report.get("runWarnings",[]),
          "metricErrors":{}}
    for key in ("first-contentful-paint","largest-contentful-paint","total-blocking-time","speed-index","total-byte-weight"):
        audit=report.get("audits",{}).get(key,{})
        data[key]=audit.get("numericValue")
        if audit.get("errorMessage") or audit.get("scoreDisplayMode")=="error":
            data["metricErrors"][key]=audit.get("errorMessage","error")
    # A missing score/metric stays missing. A canvas-rendered page may not
    # expose all LCP observations in Lighthouse; never invent a score.
    return data

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("js",type=Path);parser.add_argument("wasm",type=Path)
    args=parser.parse_args()
    chrome=shutil.which("google-chrome") or shutil.which("google-chrome-stable")
    assert chrome, "Hosted Chrome required"
    with tempfile.TemporaryDirectory() as d, sync_playwright() as p:
        result={}
        servers={}
        for mode,root in (("js",args.js),("wasm",args.wasm)):
            servers[mode]=serve(root)
            result[mode]={"browser":[],"lighthouse":[]}
        try:
            # Alternate order to avoid attributing runner drift to the renderer.
            for index, modes in enumerate((("js","wasm"),("wasm","js"))):
                for mode in modes:
                    origin=servers[mode][1]
                    result[mode]["browser"].append(cold_renderer(p,chrome,origin,mode))
                    print("WEB_RENDERER_REAL_MOBILE",mode,index,
                        json.dumps(result[mode]["browser"][-1]),flush=True)
                    result[mode]["lighthouse"].append(lighthouse(chrome,origin,Path(d)/f"{mode}-{index}.json"))
                    print("WEB_RENDERER_LIGHTHOUSE",mode,index,
                        json.dumps(result[mode]["lighthouse"][-1]),flush=True)
            # Explicit CanvasKit fallback on a separate copy of dual-target build.
            fallback=Path(d)/"fallback"
            shutil.copytree(args.wasm,fallback)
            bootstrap=fallback/"flutter_bootstrap.js"
            text=bootstrap.read_text()
            assert text.count("_flutter.loader.load(")==1, "Unsupported loader format"
            pos=text.index("_flutter.loader.load(")
            tail=text[pos:]
            # Generated PWA-disabled loader has no other config options.
            import re
            assert re.fullmatch(r"_flutter\.loader\.load\(\s*(?:\{.*\})?\s*\)\s*;?\s*", tail, re.S), "Cannot test explicit fallback safely"
            bootstrap.write_text(text[:pos]+'_flutter.loader.load({config:{renderer:"canvaskit"}});')
            httpd,origin=serve(fallback)
            try:
                result["fallback_browser"]=cold_renderer(p,chrome,origin,"js")
            finally:
                httpd.shutdown()
        finally:
            for httpd,_ in servers.values(): httpd.shutdown()
        print("WEB_RENDERER_BENCHMARK",json.dumps(result),flush=True)
        def complete_median(values):
            return statistics.median(values) if len(values)==2 and all(isinstance(v,(int,float)) for v in values) else None
        summary={mode:{"medianFirstFlutterFrame":complete_median([r["firstFrame"] for r in result[mode]["browser"]]),
                       "medianEncodedBytes":complete_median([r["cdpEncodedBytes"] for r in result[mode]["browser"]]),
                       "medianMobileLighthouse":complete_median([r["score"] for r in result[mode]["lighthouse"]]),
                       "validLighthouseScores":sum(r["score"] is not None for r in result[mode]["lighthouse"]),
                       "medianTBT":complete_median([r["total-blocking-time"] for r in result[mode]["lighthouse"]])}
                 for mode in ("js","wasm")}
        print("WEB_RENDERER_MEDIANS",json.dumps(summary),flush=True)
if __name__=="__main__": main()
