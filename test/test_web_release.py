import json
from pathlib import Path
import tempfile
import shutil
import subprocess
import unittest

from tool.prepare_web_release import CACHE_NAMES, FONT_MANIFEST_PATH, UNUSED_FA_FONTS, compact_font_manifest, prepare
from tool.verify_web_release import verify
from urllib.parse import urlsplit

REVISION = "1" * 40
BOOTSTRAP = """// Flutter loader
_flutter.buildConfig = {"builds":[{"compileTarget":"dart2js","renderer":"canvaskit","mainJsPath":"main.dart.js"},{}]};

_flutter.loader.load({
  serviceWorkerSettings: {
    serviceWorkerVersion: "2762279413"
  }
});
"""


class WebReleaseTest(unittest.TestCase):
    def fixture(self, root: Path, code: bytes = b"new main JS"):
        (root / "index.html").write_text('<html><head></head><body><script src="flutter_bootstrap.js" async></script></body></html>')
        (root / "main.dart.js").write_bytes(code)
        (root / "flutter_bootstrap.js").write_text(BOOTSTRAP)
        (root / "flutter_service_worker.js").write_text("old cache-first worker")

    def font_fixture(self, root):
        path = root / FONT_MANIFEST_PATH
        path.parent.mkdir(exist_ok=True)
        rows = [
            {"family": "MaterialIcons", "fonts": [{"asset": "fonts/MaterialIcons-Regular.otf"}]},
            {"family": "packages/font_awesome_flutter/FontAwesomeBrands",
             "fonts": [{"weight": 400, "asset": "packages/font_awesome_flutter/lib/fonts/fa-brands-400.ttf"}]},
            *[{"family": family, "fonts": [font]} for family, font in UNUSED_FA_FONTS.items()],
            {"family": "OtherFamily", "fonts": [{"asset": "other.ttf"}]},
        ]
        path.write_text(json.dumps(rows))
        for font in UNUSED_FA_FONTS.values():
            asset = path.parent / font["asset"]
            asset.parent.mkdir(parents=True, exist_ok=True)
            asset.write_bytes(b"non-served synthetic font")
        return rows

    def dual_fixture(self, root, main=b"JS fallback fixture", wasm=b"\x00asm\x01\x00\x00\x00"):
        self.fixture(root, main)
        self.font_fixture(root)
        (root / "main.dart.wasm").write_bytes(wasm)
        (root / "main.dart.mjs").write_bytes(b"export function compile() {}")
        bootstrap = BOOTSTRAP.replace('{"compileTarget":"dart2js"',
            '{"compileTarget":"dart2wasm","renderer":"skwasm","mainWasmPath":"main.dart.wasm","jsSupportRuntimePath":"main.dart.mjs"},{"compileTarget":"dart2js"')
        (root / "flutter_bootstrap.js").write_text(bootstrap)

    def test_dual_targets_are_versioned_together_and_never_preloaded(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.dual_fixture(root)
            result = prepare(root, REVISION)
            index = (root / "index.html").read_text()
            bootstrap = (root / result["bootstrap"]).read_text()
            for key in ("main", "wasm", "wasm_runtime"):
                self.assertTrue(result[key].startswith(result["asset_base"]))
                self.assertIn(result[key], bootstrap)
                self.assertNotIn(result[key], index)  # no preloading either target
                self.assertIn(result[key], result["release_files"])
            self.assertNotIn("web_font_manifest_sha256", result)
            self.assertEqual((root / result["asset_base"] / FONT_MANIFEST_PATH).read_bytes(),
                             (root / FONT_MANIFEST_PATH).read_bytes())
            def fetch(url):
                return (root / (urlsplit(url).path.lstrip("/") or "index.html")).read_bytes()
            self.assertIn(REVISION, verify(REVISION, fetch))
            (root / result["wasm"]).write_bytes(b"wrong")
            with self.assertRaisesRegex(RuntimeError, "Dual-target artifact differs"):
                verify(REVISION, fetch)

    def test_dual_build_rejects_incomplete_pair_before_release_mutation(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.dual_fixture(root)
            (root / "main.dart.mjs").unlink()
            with self.assertRaisesRegex(ValueError, "Incomplete WebAssembly"):
                prepare(root, REVISION)
            self.assertFalse((root / "release.json").exists())
            self.assertFalse((root / "releases").exists())

    def test_compact_only_unused_web_font_declarations_and_verify_hash(self):
        from hashlib import sha256
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            main = b'compiled "FontAwesomeBrands","font_awesome_flutter"'
            self.fixture(root, main)
            rows = self.font_fixture(root)
            result = prepare(root, REVISION)
            data = (root / result["asset_base"] / FONT_MANIFEST_PATH).read_bytes()
            self.assertEqual(json.loads((root / FONT_MANIFEST_PATH).read_bytes()), rows)
            self.assertEqual(json.loads(data), [row for row in rows if row["family"] not in UNUSED_FA_FONTS])
            self.assertEqual(result["web_font_manifest_sha256"], sha256(data).hexdigest())
            for font in UNUSED_FA_FONTS.values():
                self.assertEqual((root / "assets" / font["asset"]).read_bytes(), b"non-served synthetic font")
            def fetch(url):
                return (root / (urlsplit(url).path.lstrip("/") or "index.html")).read_bytes()
            self.assertIn(REVISION, verify(REVISION, fetch))
            (root / result["asset_base"] / FONT_MANIFEST_PATH).write_text(json.dumps(rows))
            with self.assertRaisesRegex(RuntimeError, "Public font manifest"):
                verify(REVISION, fetch)

    def test_referenced_font_in_main_or_deferred_part_preserves_full_versioned_manifest(self):
        for filename in ("main.dart.js", "main.dart.js_1.part.js"):
            with self.subTest(filename=filename), tempfile.TemporaryDirectory() as d:
                root = Path(d)
                main = b'compiled "FontAwesomeBrands","font_awesome_flutter"'
                self.fixture(root, main)
                self.font_fixture(root)
                path = root / FONT_MANIFEST_PATH
                before = path.read_bytes()
                (root / filename).write_bytes(b'compiled "FontAwesomeSolid","font_awesome_flutter"')
                result = prepare(root, REVISION)
                self.assertEqual(path.read_bytes(), before)
                self.assertEqual((root / result["asset_base"] / FONT_MANIFEST_PATH).read_bytes(), before)
                self.assertNotIn("web_font_manifest_sha256", result)

    def test_unrecognized_font_layout_and_wasm_are_not_pruned(self):
        main = b'compiled "FontAwesomeBrands","font_awesome_flutter"'
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            rows = self.font_fixture(root)
            path = root / FONT_MANIFEST_PATH
            rows[2]["fonts"][0] = {"weight": 401, "asset": "changed-package-font.ttf"}
            # Simulate a new package font layout without changing the checked-in mapping.
            path.write_text(json.dumps(rows))
            self.assertIsNone(compact_font_manifest(root, main))
            self.font_fixture(root)
            (root / "main.dart.wasm").write_bytes(b"wasm synthetic")
            self.assertIsNone(compact_font_manifest(root, main))

    def test_versioned_entrypoints_and_legacy_cleanup(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root)
            result = prepare(root, REVISION)
            self.assertEqual(json.loads((root / "release.json").read_text()), result)
            index = (root / "index.html").read_text()
            self.assertIn(result["bootstrap"], index)
            self.assertEqual(index.count(f'<link rel="preload" as="script" href="{result["main"]}">'), 1)
            self.assertIn(f'name="fam-release" content="{REVISION}"', index)
            bootstrap = (root / result["bootstrap"]).read_text()
            self.assertIn(result["main"], bootstrap)
            self.assertNotIn("serviceWorkerSettings", bootstrap)
            self.assertIn(f'assetBase:"/{result["asset_base"]}"', bootstrap)
            self.assertIn("registration.scope === scope", bootstrap)
            self.assertIn("registration.unregister()", bootstrap)
            self.assertEqual((root / result["main"]).read_bytes(), (root / "main.dart.js").read_bytes())
            self.assertEqual((root / result["bootstrap"]).read_bytes(), (root / "flutter_bootstrap.js").read_bytes())
            worker = (root / "flutter_service_worker.js").read_text()
            for name in CACHE_NAMES:
                self.assertIn(name, worker)
                self.assertIn(name, bootstrap)
            self.assertNotIn("addEventListener('fetch'", worker)
            for forbidden in ("localStorage", "sessionStorage", "indexedDB", "document.cookie", "location.reload"):
                self.assertNotIn(forbidden, worker)
                self.assertNotIn(forbidden, bootstrap)

    @unittest.skipUnless(shutil.which("node"), "Node.js unavailable")
    def test_safe_update(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root)
            prepare(root, REVISION)
            index = (root / "index.html").read_text()
            watcher = index.split('<script id="fam-update">')[1].split('</script>')[0]
            subprocess.run(["node", "-e", r"""
const assert = require('node:assert/strict');
const vm = require('node:vm');
const current = '1'.repeat(40), latest = '2'.repeat(40);
async function run({path='/member/status/123', edit, commit=latest, hidden=false, fail=false}={}) {
  const handlers = {}, buttons = {}, nav = [], location = new URL(path,'https://famedia.web.id');
  let calls=0, removed=false;
  location.replace = url => nav.push(url);
  const on = (name, fn) => handlers[name] = fn;
  const document = {
    hidden, hasFocus:()=>true, addEventListener:on,
    querySelector:()=>({content:current}), body:{appendChild(){}},
    createElement:()=>({style:{},setAttribute(){},remove(){removed=true;},
      appendChild(b){buttons[b.textContent]=b.onclick;}})
  };
  const window = {addEventListener:on, confirm:()=>false};
  vm.runInNewContext(process.argv[1],{document,window,navigator:{onLine:true},location,
    history:{replaceState(){}}, URL, AbortController, setTimeout, clearTimeout,
    setInterval(fn){handlers.tick=fn;},
    async fetch(url,opts){
      calls++;
      assert.equal(url,'/release.json');
      assert.equal(opts.credentials,'omit');
      if(edit) handlers[edit]({});
      if(fail) throw Error('offline');
      return {ok:true,json:async()=>({commit})};
    }});
  await handlers.DOMContentLoaded?.();
  await handlers.visibilitychange?.();
  await handlers.tick?.();
  return {nav,buttons,calls,window,removed:()=>removed};
}
(async()=>{
  const fresh=await run();
  assert.deepEqual(fresh.nav,['https://famedia.web.id/member/status/123?_fam_update='+latest]);
  for(const edit of ['pointerdown','input','change','keydown','drop','paste','compositionstart']){
    const active=await run({edit});
    assert.equal(active.nav.length,0);
    active.buttons.Perbarui();
    assert.equal(active.nav.length,0);
    active.buttons.Nanti();
    assert.ok(active.removed());
  }
  for(const arg of [{commit:current},{commit:'invalid'},{fail:true}]){
    const same=await run(arg);
    assert.equal(same.calls,1);
    assert.equal(same.nav.length,0);
    assert.deepEqual(same.buttons,{});
  }
  for(const arg of [{hidden:true},{path:'/?code=x'},{path:'/#access_token=x'},
                    {path:'/auth/callback'},{path:'/?_fam_update='+latest}]){
    assert.equal((await run(arg)).calls,0);
  }
})().catch(e=>{console.error(e);process.exitCode=1;});
""", watcher], check=True)

    def test_new_bundle_gets_new_filenames_and_same_bundle_is_stable(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root, b"build A")
            first = prepare(root, REVISION)
            self.fixture(root, b"build A")
            same = prepare(root, "2" * 40)
            self.fixture(root, b"build B")
            second = prepare(root, "3" * 40)
            self.assertEqual(first["main"], same["main"])
            self.assertEqual(first["bootstrap"], same["bootstrap"])
            self.assertNotEqual(first["main"], second["main"])
            self.assertNotEqual(first["bootstrap"], second["bootstrap"])

    @unittest.skipUnless(shutil.which("node"), "Node.js unavailable")
    def test_worker_retires_only_flutter_cache_and_preserves_other_storage(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root)
            prepare(root, REVISION)
            # Execute the replacement worker with browser-like mocked APIs.
            check = """
const fs = require('fs');
const vm = require('vm');
const assert = require('assert/strict');
(async () => {
  const events = {};
  const removed = [];
  let skipped = 0, claimed = 0, unregistered = 0;
  vm.runInNewContext(fs.readFileSync(process.argv[1], 'utf8'), {
    self: {
      addEventListener: (name, handler) => events[name] = handler,
      skipWaiting: async () => { skipped++; },
      clients: {claim: async () => { claimed++; }},
      registration: {unregister: async () => { unregistered++; }},
    },
    caches: {delete: async name => { removed.push(name); }},
  });
  let pending;
  events.install({waitUntil: p => pending = p});
  await pending;
  events.activate({waitUntil: p => pending = p});
  await pending;
  assert.equal(skipped, 1);
  assert.equal(claimed, 1);
  assert.equal(unregistered, 1);
  assert.equal(events.fetch, undefined);
  assert.deepEqual(removed.sort(), ['flutter-app-cache', 'flutter-app-manifest', 'flutter-temp-cache']);
})().catch(error => { console.error(error); process.exitCode = 1; });
"""
            subprocess.run(["node", "-e", check, str(root / "flutter_service_worker.js")], check=True)

    def test_public_verification_detects_stale_shell_and_mismatched_bundle(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root)
            result = prepare(root, REVISION)
            def fetch(url):
                return (root / (urlsplit(url).path.lstrip("/") or "index.html")).read_bytes()
            self.assertIn(REVISION, verify(REVISION, fetch))
            index = (root / "index.html").read_text()
            (root / "index.html").write_text(index.replace(REVISION, "2" * 40))
            with self.assertRaisesRegex(RuntimeError, "Public HTML"):
                verify(REVISION, fetch)
            (root / "index.html").write_text(index)
            (root / result["main"]).write_bytes(b"stale cached main")
            with self.assertRaisesRegex(RuntimeError, "main bytes differ"):
                verify(REVISION, fetch)

    def test_reject_unexpected_bootstrap_without_modifying_build(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            self.fixture(root)
            (root / "flutter_bootstrap.js").write_text("unexpected bootstrap")
            original = (root / "index.html").read_bytes()
            with self.assertRaisesRegex(ValueError, "Unexpected Flutter bootstrap"):
                prepare(root, REVISION)
            self.assertEqual((root / "index.html").read_bytes(), original)
            self.assertEqual((root / "flutter_service_worker.js").read_text(), "old cache-first worker")
            self.assertFalse((root / "release.json").exists())


if __name__ == "__main__":
    unittest.main()
