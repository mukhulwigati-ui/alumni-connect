"""Cold mobile comparison of two local public Flutter release builds."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import tempfile
import threading
from playwright.sync_api import sync_playwright
from synthetic_member_inbox_probe import probe as member_probe

class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, format, *args): pass

def serve(root):
    server = ThreadingHTTPServer(("127.0.0.1",0), partial(Quiet,directory=root))
    threading.Thread(target=server.serve_forever,daemon=True).start()
    return server,f"http://127.0.0.1:{server.server_port}/"

def browser_probe(p,chrome,url):
    browser = p.chromium.launch(executable_path=chrome,args=["--no-sandbox"])
    ctx=browser.new_context(viewport={"width":390,"height":844},device_scale_factor=2,
        is_mobile=True,has_touch=True,service_workers="block")
    page=ctx.new_page()
    page.route("https://*.supabase.co/**",lambda r:r.abort())
    page.route("https://fam-media-api.mukhulwigati.workers.dev/**",lambda r:r.abort())
    errors=[]
    page.on("pageerror",lambda error:errors.append(str(error)))
    page.goto(url,wait_until="domcontentloaded",timeout=60000)
    page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length===1",timeout=90000)
    page.wait_for_function("performance.getEntriesByType('resource').some(x=>x.name.endsWith('/assets/assets/images/fam_logo_ui.png'))",timeout=30000)
    result=page.evaluate("""() => ({firstFrame:performance.getEntriesByName('fam_flutter_first_frame')[0].startTime,
       app:!!document.querySelector('flutter-view,flt-glass-pane'),
       loadingRemoved:!document.getElementById('fam-app-loading'),
       fcp:performance.getEntriesByName('first-contentful-paint')[0]?.startTime})""")
    assert result["app"] and result["loadingRemoved"] and not errors, errors
    browser.close()
    return result

def lighthouse(chrome,url,path):
    subprocess.run(["npx","--yes","lighthouse@12.8.2",url,
      "--only-categories=performance","--output=json",f"--output-path={path}",
      "--chrome-flags=--headless --no-sandbox --disable-dev-shm-usage",
      "--quiet","--max-wait-for-load=45000"],
      env={**os.environ,"CHROME_PATH":chrome},check=True,timeout=150)
    result=json.loads(path.read_text())
    assert not result.get("runtimeError"), result.get("runtimeError")
    values={"score":result["categories"]["performance"]["score"]*100}
    for key in ("first-contentful-paint","largest-contentful-paint","speed-index","total-blocking-time","total-byte-weight"):
        values[key]=result["audits"][key]["numericValue"]
    return values

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline",type=Path);parser.add_argument("candidate",type=Path)
    a=parser.parse_args()
    chrome=shutil.which("google-chrome") or shutil.which("google-chrome-stable")
    assert chrome
    result={key:{"browser":[],"lighthouse":[],"approvedInbox":[]} for key in ("baseline","candidate")}
    servers={key:serve(path) for key,path in (("baseline",a.baseline),("candidate",a.candidate))}
    try:
        with sync_playwright() as p,tempfile.TemporaryDirectory() as d:
            for index,order in enumerate((("baseline","candidate"),("candidate","baseline"))):
                for key in order:
                    url=servers[key][1]+"?app=web"
                    result[key]["browser"].append(browser_probe(p,chrome,url))
                    result[key]["lighthouse"].append(lighthouse(chrome,url,Path(d)/f"{key}-{index}.json"))
                    result[key]["approvedInbox"].append(member_probe(p,chrome,servers[key][1],deferred=(key=="candidate")))
    finally:
        for server,_ in servers.values(): server.shutdown()
    print("WEB_STARTUP_COMPARISON",json.dumps(result),flush=True)
    print("WEB_STARTUP_MEDIANS",json.dumps({k:{
        "firstFrame":statistics.median(r["firstFrame"] for r in v["browser"]),
        "mobileScore":statistics.median(r["score"] for r in v["lighthouse"]),
        "TBT":statistics.median(r["total-blocking-time"] for r in v["lighthouse"]),
        "bytes":statistics.median(r["total-byte-weight"] for r in v["lighthouse"]),
        "coldInboxTap":statistics.median(r["cold"]["tapToVisibleInboxMs"] for r in v["approvedInbox"]),
        "warmInboxTap":statistics.median(r["warm"]["tapToVisibleInboxMs"] for r in v["approvedInbox"])} for k,v in result.items()}),flush=True)
if __name__=="__main__": main()
