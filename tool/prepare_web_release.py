"""Fingerprint FAM's generated Flutter entrypoints and retire its old app-shell cache.

Flutter 3.35 generates a service worker which can serve an older main.dart.js.
The content-addressed entrypoints pass through that worker as unknown resources
and receive normal HTTP caching. Stable aliases remain for older HTML/bootstraps.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re

try:
    from tool.web_release_assets import bundle, retain, validate_records
except ModuleNotFoundError:
    from web_release_assets import bundle, retain, validate_records

CACHE_NAMES = ("flutter-app-cache", "flutter-app-manifest", "flutter-temp-cache")

# Only retire the generated Flutter registration, not other service workers,
# application databases, authentication storage, or user-uploaded content.
RETIRE_IN_PAGE = r"""
(async () => {
  try {
    if (!('serviceWorker' in navigator)) return;
    const script = new URL('flutter_service_worker.js', document.baseURI);
    const scope = new URL('./', document.baseURI).href;
    const registrations = await navigator.serviceWorker.getRegistrations();
    const legacy = registrations.filter(registration =>
      registration.scope === scope &&
      [registration.active, registration.waiting, registration.installing].some(worker => {
        if (!worker) return false;
        const url = new URL(worker.scriptURL);
        return url.origin === script.origin && url.pathname === script.pathname;
      })
    );
    if (!legacy.length) return;
    await Promise.allSettled(legacy.map(registration => registration.unregister()));
    if ('caches' in window) {
      await Promise.allSettled(['flutter-app-cache', 'flutter-app-manifest', 'flutter-temp-cache']
        .map(name => caches.delete(name)));
    }
  } catch (_) {
    // Web startup must not depend on browser cache permissions.
  }
})();
"""

# Existing tabs may update the legacy service worker before they obtain new HTML.
# This small replacement deliberately does not intercept fetches or reload tabs.
RETIRE_WORKER = r"""'use strict';
self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil((async () => {
  try {
    await Promise.allSettled(['flutter-app-cache', 'flutter-app-manifest', 'flutter-temp-cache']
      .map(name => caches.delete(name)));
    await self.clients.claim();
  } finally {
    await self.registration.unregister();
  }
})()));
"""

BUILD_CONFIG = re.compile(r'(?m)^_flutter\.buildConfig\s*=\s*(\{[^\n]*\});\s*$')
LOAD = re.compile(
    r'(?m)^_flutter\.loader\.load\(\s*(?:\{\s*(?:serviceWorkerSettings\s*:\s*'
    r'\{\s*serviceWorkerVersion\s*:\s*(?:["\'][^"\']+["\']|null)\s*,?\s*\}\s*,?\s*)?\}\s*)?\);?\s*$'
)
SCRIPT = re.compile(r'<script\b[^>]*\bsrc=["\']flutter_bootstrap\.js["\'][^>]*>\s*</script>', re.I)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# Flutter registers every font in FontManifest.json when initializing its
# engine. The package currently declares Solid/Regular, but the compiled app
# only has four FontAwesomeBrands icon constants. Keep actual font files
# available; remove just the two unused declarations from the web manifest.
# Exact family/asset matching and compiler-output guards make this fail safe
# when the package or compiler changes.
FONT_MANIFEST_PATH = "assets/FontManifest.json"
UNUSED_FA_FONTS = {
    "packages/font_awesome_flutter/FontAwesomeRegular":
        {"weight": 400, "asset": "packages/font_awesome_flutter/lib/fonts/fa-regular-400.ttf"},
    "packages/font_awesome_flutter/FontAwesomeSolid":
        {"weight": 900, "asset": "packages/font_awesome_flutter/lib/fonts/fa-solid-900.ttf"},
}


def compact_font_manifest(directory: Path, main: bytes) -> bytes | None:
    """Return the web-only optimized manifest, or preserve an unknown build.

    No font asset is deleted, and no native Flutter project file is changed.
    If a compiled Dart JS app uses either family, retain the full manifest.
    Versioned assetBase isolates the new and old manifests without cache
    invalidation or a transition release. Root assets remain complete for old
    clients. Wasm or an unrecognized manifest is never pruned.
    """
    path = directory / FONT_MANIFEST_PATH
    if not path.is_file() or any(directory.glob("*.wasm")) or any(directory.glob("main.dart*.mjs")):
        return None
    # Check all supported compiler outputs before deciding whether to trim
    # anything, even if a future app no longer includes any brand icons.
    compiled = [main] + [part.read_bytes() for part in sorted(directory.rglob("*.part.js"))]
    for family in UNUSED_FA_FONTS:
        token = family.rsplit("/", 1)[-1].encode()
        if any(token in code for code in compiled):
            return None
    if b"FontAwesomeBrands" not in main or b"font_awesome_flutter" not in main:
        return None
    try:
        rows = json.loads(path.read_bytes())
    except (ValueError, OSError):
        return None
    if not isinstance(rows, list) or any(not isinstance(row, dict) or
            not isinstance(row.get("family"), str) or not isinstance(row.get("fonts"), list)
            for row in rows):
        return None
    families = {row["family"]: row for row in rows}
    if len(families) != len(rows):
        return None
    for family, font in UNUSED_FA_FONTS.items():
        if families.get(family) != {"family": family, "fonts": [font]}:
            return None
    if ("MaterialIcons" not in families or
            "packages/font_awesome_flutter/FontAwesomeBrands" not in families):
        return None

    compact = [row for row in rows if row["family"] not in UNUSED_FA_FONTS]
    return json.dumps(compact, separators=(",", ":"), ensure_ascii=False).encode("utf-8")


def prepare(directory: Path, revision: str, *, retain_live: bool = False, retention_fetch=None) -> dict:
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full Git commit SHA")
    html_path = directory / "index.html"
    bootstrap_path = directory / "flutter_bootstrap.js"
    main_path = directory / "main.dart.js"
    html = html_path.read_text(encoding="utf-8")
    bootstrap = bootstrap_path.read_text(encoding="utf-8")
    main = main_path.read_bytes()
    if not main:
        raise ValueError("Missing main.dart.js content")
    font_manifest = compact_font_manifest(directory, main)
    main_sha = digest(main)
    prefix, public_files = bundle(directory, main, font_manifest)
    main_name = prefix + f"main.{main_sha[:20]}.dart.js"
    dual = prefix + "main.dart.wasm" in public_files
    config_match = BUILD_CONFIG.search(bootstrap)
    if not config_match:
        raise ValueError("Unexpected Flutter bootstrap build config")
    config = json.loads(config_match.group(1))
    builds = [entry for entry in config.get("builds", []) if entry]
    js = [entry for entry in builds if entry.get("compileTarget") == "dart2js"]
    wasm = [entry for entry in builds if entry.get("compileTarget") == "dart2wasm"]
    if (len(js) != 1 or js[0].get("mainJsPath") != "main.dart.js"
            or js[0].get("renderer") != "canvaskit"
            or len(wasm) != int(dual) or len(builds) != 1 + int(dual)):
        raise ValueError("Unexpected Dart compiler targets; refusing mixed or incomplete release")
    js[0]["mainJsPath"] = main_name
    if dual:
        if (wasm[0].get("mainWasmPath") != "main.dart.wasm"
                or wasm[0].get("jsSupportRuntimePath") != "main.dart.mjs"
                or wasm[0].get("renderer") != "skwasm"):
            raise ValueError("Unexpected Skwasm runtime layout")
        wasm[0]["mainWasmPath"] = prefix + "main.dart.wasm"
        wasm[0]["jsSupportRuntimePath"] = prefix + "main.dart.mjs"
    bootstrap, entry_count = BUILD_CONFIG.subn(
        lambda _: "_flutter.buildConfig = " + json.dumps(config, separators=(",", ":")) + ";\n", bootstrap)
    bootstrap, load_count = LOAD.subn(lambda _: RETIRE_IN_PAGE + f'\n_flutter.loader.load({{config:{{assetBase:"/{prefix}"}}}});\n', bootstrap)
    if entry_count != 1 or load_count != 1:
        raise ValueError("Unexpected Flutter bootstrap format; refusing to publish unversioned application")
    bootstrap_bytes = bootstrap.encode("utf-8")
    bootstrap_sha = digest(bootstrap_bytes)
    bootstrap_name = f"flutter_bootstrap.{bootstrap_sha[:20]}.js"
    # The stable alias is only a fallback for an interrupted/older navigation.
    # New HTML always requests the fingerprinted script, not the mutable alias.
    html, script_count = SCRIPT.subn(
        lambda _: f'<script src="{bootstrap_name}" async '
                  'onerror="this.onerror=null;this.src=\'flutter_bootstrap.js\'"></script>',
        html,
    )
    if script_count != 1 or html.count("</head>") != 1:
        raise ValueError("Unexpected Flutter HTML entrypoint")
    watcher = Path(__file__).with_name("web_update.js").read_text(encoding="utf-8")
    # The Flutter loader appends the entrypoint script only after bootstrap.
    # Start the exact, same-origin script download during HTML parsing; no
    # extra evaluation, stale alias, or different credential modes.
    # In a dual-target build only Flutter may choose the runtime. Preloading
    # even one target would waste bandwidth for browsers choosing the other.
    preload = "" if dual else f'<link rel="preload" as="script" href="{main_name}">\n'
    html = html.replace("</head>", preload +
                        f'<meta name="fam-release" content="{revision}">\n'
                        f'<script id="fam-update">{watcher}</script>\n</head>')
    manifest = {
        "commit": revision,
        "main": main_name,
        "main_sha256": main_sha,
        "bootstrap": bootstrap_name,
        "bootstrap_sha256": bootstrap_sha,
    }
    manifest["asset_base"] = prefix
    if dual:
        manifest["wasm"] = prefix + "main.dart.wasm"
        manifest["wasm_runtime"] = prefix + "main.dart.mjs"
        for name in ("wasm", "wasm_runtime"):
            manifest[name + "_sha256"] = digest(public_files[manifest[name]])
    if font_manifest is not None:
        manifest["web_font_manifest_sha256"] = digest(font_manifest)
    public_files[bootstrap_name] = bootstrap_bytes
    manifest["release_files"] = {name: {"sha256": digest(value), "size": len(value)}
                                 for name, value in public_files.items()}
    validate_records(manifest["release_files"])
    # Keep old compiler chunks and assets by exact hash before publishing.
    # CI uses only synthetic fixtures; the production dispatcher fetches the
    # current public site through the bounded, allowlisted retention helper.
    if retain_live:
        if retention_fetch is None:
            retain(directory, manifest)
        else:
            retain(directory, manifest, retention_fetch)
    for name, value in public_files.items():
        path = directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(value)
    bootstrap_path.write_bytes(bootstrap_bytes)
    (directory / "flutter_service_worker.js").write_text(RETIRE_WORKER, encoding="utf-8")
    (directory / "release.json").write_text(json.dumps(manifest, sort_keys=True) + "\n", encoding="utf-8")
    html_path.write_text(html, encoding="utf-8")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("revision")
    parser.add_argument("--retain-live", action="store_true")
    args = parser.parse_args()
    print(json.dumps(prepare(args.directory, args.revision, retain_live=args.retain_live), sort_keys=True))


if __name__ == "__main__":
    main()
