import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import urlsplit

from tool.web_release_assets import bundle, digest, retain, check_path
from tool.prepare_web_release import prepare
from test_web_release import BOOTSTRAP

def fixture(root: Path, name: str, body: bytes):
    root.mkdir()
    (root / "index.html").write_text('<html><head></head><body><script src="flutter_bootstrap.js" async></script></body></html>')
    (root / "flutter_bootstrap.js").write_text(BOOTSTRAP)
    (root / "main.dart.js").write_bytes(body)
    (root / "main.dart.js_1.part.js").write_bytes(body+b"-lazy")
    (root / "assets").mkdir()
    (root / "assets" / "image.png").write_bytes(body+b"-image")
    return root

def fetch_from(root):
    def fetch(url, limit):
        name=urlsplit(url).path.lstrip("/")
        value=(root / name).read_bytes()
        assert len(value) <= limit
        return value
    return fetch

class VersionedPublicReleaseTest(unittest.TestCase):
    def test_retain_two_old_releases_with_distinct_chunks_and_assets(self):
        with TemporaryDirectory() as d:
            root = Path(d)
            a = fixture(root / "a", "a", b"build a")
            b = fixture(root / "b", "b", b"build b")
            c = fixture(root / "c", "c", b"build c")
            e = fixture(root / "e", "e", b"build e")
            ma = prepare(a, "a"*40)
            mb = prepare(b, "b"*40, retain_live=True, retention_fetch=fetch_from(a))
            mc = prepare(c, "c"*40, retain_live=True, retention_fetch=fetch_from(b))
            me = prepare(e, "d"*40, retain_live=True, retention_fetch=fetch_from(c))
            for manifest, source in [(mb, b), (mc, c)]:
                for name, record in manifest["release_files"].items():
                    self.assertEqual((e/name).read_bytes(), (source/name).read_bytes())
            self.assertFalse((e/ma["main"]).exists())
            self.assertEqual(len(me["retained"]), 2)
            self.assertEqual((e/me["asset_base"]/"main.dart.js_1.part.js").read_bytes(), b"build e-lazy")
            self.assertEqual((e/mc["asset_base"]/"main.dart.js_1.part.js").read_bytes(), b"build c-lazy")
            self.assertEqual((e/mc["asset_base"]/"assets/image.png").read_bytes(), b"build c-image")

    def test_reject_tampered_prior_chunk_before_release_mutation(self):
        with TemporaryDirectory() as d:
            root=Path(d)
            a=fixture(root/"a", "a", b"a")
            b=fixture(root/"b", "b", b"b")
            ma=prepare(a,"a"*40)
            (a/ma["asset_base"]/"main.dart.js_1.part.js").write_bytes(b"x--")
            with self.assertRaisesRegex(ValueError, "Previous public release asset bytes differ"):
                prepare(b,"b"*40,retain_live=True,retention_fetch=fetch_from(a))
            self.assertFalse((b/"release.json").exists())
            self.assertFalse((b/"releases").exists())

    def test_retain_complete_old_dual_runtime_and_full_fonts(self):
        with TemporaryDirectory() as d:
            root=Path(d)
            a=fixture(root/"a", "a", b"old")
            b=fixture(root/"b", "b", b"new")
            for directory,marker in ((a,b"old"),(b,b"new")):
                (directory/"main.dart.wasm").write_bytes(b"\x00asm"+marker)
                (directory/"main.dart.mjs").write_bytes(marker)
                config=BOOTSTRAP.replace('{"compileTarget":"dart2js"',
                    '{"compileTarget":"dart2wasm","renderer":"skwasm","mainWasmPath":"main.dart.wasm","jsSupportRuntimePath":"main.dart.mjs"},{"compileTarget":"dart2js"')
                (directory/"flutter_bootstrap.js").write_text(config)
                (directory/"assets/FontManifest.json").write_bytes(marker)
            ma=prepare(a,"a"*40)
            mb=prepare(b,"b"*40,retain_live=True,retention_fetch=fetch_from(a))
            for key in ("main","wasm","wasm_runtime"):
                self.assertEqual((b/ma[key]).read_bytes(),(a/ma[key]).read_bytes())
            self.assertEqual((b/ma["asset_base"]/"assets/FontManifest.json").read_bytes(),b"old")
            self.assertEqual((b/mb["asset_base"]/"assets/FontManifest.json").read_bytes(),b"new")
    def test_paths_cannot_reference_private_or_arbitrary_urls(self):
        for name in ("../private", "https://example.com/data", "releases/"+"a"*64+"/assets/../secret", "release.json", "index.html", "releases/"+"a"*64+"/assets/%2e%2e/private"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                check_path(name)
