"""Targeted actual browser probe; only synthetic local account and no live APIs."""
import argparse
import json
from pathlib import Path
import shutil
from playwright.sync_api import sync_playwright
from benchmark_prepared_dual import serve
from synthetic_member_inbox_probe import probe

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("js",type=Path);parser.add_argument("wasm",type=Path)
    parser.add_argument("--screenshots",type=Path,default=Path("build/synthetic-inbox-screenshots"))
    args=parser.parse_args()
    chrome=shutil.which("google-chrome") or shutil.which("google-chrome-stable")
    assert chrome and shutil.which("tesseract"), "Hosted browser and OCR required"
    failures=[]
    with sync_playwright() as p:
        for label,root in (("js",args.js),("wasm",args.wasm)):
            httpd,url=serve(root,"br")
            try:
                result=probe(p,chrome,url,deferred=False,screenshots=args.screenshots,tag=label)
                print("TARGETED_PREPARED_APPROVED_INBOX",label,json.dumps(result),flush=True)
            except Exception as error:
                import traceback
                failures.append(label)
                print("TARGETED_PREPARED_APPROVED_INBOX_FAILURE",label,repr(error),flush=True)
                traceback.print_exc()
            finally:
                httpd.shutdown();httpd.server_close()
    if failures:
        raise RuntimeError("Unpassed actual synthetic Inbox target: "+", ".join(failures))
if __name__=="__main__":main()
