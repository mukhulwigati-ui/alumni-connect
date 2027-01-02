"""Smoke the actual release-mode Flutter entry and compiler's lazy part URLs.

Only local synthetic pages are opened. Never sign into a real alumni account.
Run in CI after the production-like web build and release preparation.
"""
import argparse
from functools import partial
import gzip
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
from playwright.sync_api import sync_playwright
from web_release_assets import bundle, digest, retain
from urllib.parse import urlsplit


class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


def server(root):
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), partial(Quiet, directory=root))
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd, f"http://127.0.0.1:{httpd.server_port}/"


def compiler_fixture(page, root):
    """Use actual Dart outputs and simulate Pages replacing its served directory."""
    manifests = {}
    public = root / "live"
    for marker in ("old", "new"):
        source = root / marker
        source.mkdir()
        (source / "main.dart").write_text(
            "import 'feature.dart' deferred as feature;\n"
            "import 'dart:html';\n"
            "void main() { querySelector('#load')!.onClick.listen((_) async {\n"
            "await feature.loadLibrary(); querySelector('#result')!.text=feature.value(); }); }\n")
        (source / "feature.dart").write_text(f"String value() => '{marker}';")
        subprocess.run(["dart", "compile", "js", "-O4", "-o", str(source/"main.dart.js"),
                        str(source/"main.dart")], check=True)
        prefix, files = bundle(source, (source/"main.dart.js").read_bytes(), None)
        assert any(name.endswith(".part.js") for name in files)
        snapshot = root / f"{marker}-publish"
        snapshot.mkdir()
        for name, data in files.items():
            path = snapshot / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        main = next(name for name in files if name.endswith(".dart.js"))
        (snapshot/"index.html").write_text(
            f'<button id="load">Load</button><p id="result"></p><script defer src="/{main}"></script>')
        manifest = {"commit": ("a" if marker == "old" else "b") * 40,
            "release_files": {name:{"sha256":digest(data),"size":len(data)} for name,data in files.items()}}
        (snapshot/"release.json").write_text(json.dumps(manifest))
        manifests[marker] = manifest
    (root/"old-publish").rename(public)
    httpd,origin=server(public)
    try:
        old=page.context.new_page()
        old.goto(origin)
        # Old tab loaded main JS; it has never attempted to load its module.
        assert old.locator("#result").inner_text() == ""
        def previous_fetch(url,limit):
            data=(public/urlsplit(url).path.lstrip("/")).read_bytes()
            assert len(data) <= limit
            return data
        replacement=root/"new-publish"
        retain(replacement,manifests["new"],fetch=previous_fetch)
        # Real serving directory replacement, not two simultaneously active roots.
        public.rename(root/"retired")
        replacement.rename(public)
        page.goto(origin)
        for tab,marker in ((page,"new"),(old,"old")):
            with tab.expect_response(lambda response: response.url.endswith(".part.js")) as event:
                tab.locator("#load").click()
            assert event.value.status == 200
            assert "/releases/" in event.value.url
            tab.wait_for_function(f"document.querySelector('#result').textContent === '{marker}'")
        old.close()
    finally:
        httpd.shutdown()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    args = parser.parse_args()
    manifest = json.loads((args.build / "release.json").read_text())
    assert any(name.endswith(".part.js") for name in manifest["release_files"]), "Actual Flutter build did not split a module"
    main_path = args.build / manifest["main"]
    data = main_path.read_bytes()
    print(json.dumps({"main_bytes": len(data), "main_gzip_bytes": len(gzip.compress(data, mtime=0)),
                      "parts": {name: record["size"] for name, record in manifest["release_files"].items()
                                if name.endswith(".part.js")}}), flush=True)
    with sync_playwright() as p, tempfile.TemporaryDirectory() as temporary:
        chrome = shutil.which("google-chrome") or shutil.which("google-chrome-stable")
        browser = p.chromium.launch(executable_path=chrome, args=["--no-sandbox"])
        context = browser.new_context(viewport={"width":390,"height":844}, is_mobile=True,
            has_touch=True, device_scale_factor=2, service_workers="block")
        page = context.new_page()
        requests=[]; errors=[]
        page.on("request", lambda request: requests.append(request.url))
        page.on("pageerror", lambda error: errors.append(str(error)))
        # No production API or member access even if startup regresses.
        page.route("https://*.supabase.co/**", lambda route: route.abort())
        page.route("https://fam-media-api.mukhulwigati.workers.dev/**", lambda route: route.abort())
        httpd, origin = server(args.build)
        try:
            page.goto(origin+"?app=web", wait_until="domcontentloaded", timeout=60000)
            page.wait_for_function("performance.getEntriesByName('fam_flutter_first_frame').length === 1", timeout=90000)
            page.wait_for_function("performance.getEntriesByType('resource').some(x => x.name.endsWith('/assets/assets/images/fam_logo_ui.png'))", timeout=30000)
            metrics = page.evaluate("""() => ({first_frame: performance.getEntriesByName('fam_flutter_first_frame')[0].startTime,
                app: !!document.querySelector('flutter-view,flt-glass-pane'),
                loading_removed: !document.getElementById('fam-app-loading'),
                paints: performance.getEntriesByType('paint').map(p=>({name:p.name,ms:p.startTime}))})""")
            assert metrics["app"] and metrics["loading_removed"]
            assert not errors, errors
            assert origin+manifest["main"] in requests
            assert origin+manifest["asset_base"]+"assets/FontManifest.json" in requests
            assert not any(url.endswith(".part.js") for url in requests), "Deferred code fetched before sign-in"
            assert not any("supabase.co/" in url for url in requests), "Unexpected production data request"
            print("actual_compiled_signed_out_startup", json.dumps(metrics), flush=True)
        finally:
            httpd.shutdown()
        compiler_fixture(page, Path(temporary))
        print("actual_dart_compiler_N_minus_1_open_tab_after_directory_replace_passed", flush=True)
        browser.close()

if __name__ == "__main__":
    main()
