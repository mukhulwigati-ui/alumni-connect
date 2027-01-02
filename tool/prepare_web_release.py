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

ENTRYPOINT = re.compile(r'("mainJsPath"\s*:\s*")main\.dart\.js(")')
LOAD = re.compile(
    r'(?m)^_flutter\.loader\.load\(\{\s*serviceWorkerSettings\s*:\s*'
    r'\{\s*serviceWorkerVersion\s*:\s*["\'][^"\']+["\']\s*,?\s*\}\s*,?\s*\}\);?\s*$'
)
SCRIPT = re.compile(r'<script\b[^>]*\bsrc=["\']flutter_bootstrap\.js["\'][^>]*>\s*</script>', re.I)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def prepare(directory: Path, revision: str) -> dict[str, str]:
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
    main_sha = digest(main)
    main_name = f"main.{main_sha[:20]}.dart.js"
    bootstrap, entry_count = ENTRYPOINT.subn(r"\g<1>" + main_name + r"\g<2>", bootstrap)
    bootstrap, load_count = LOAD.subn(lambda _: RETIRE_IN_PAGE + "\n_flutter.loader.load();\n", bootstrap)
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
    html = html.replace("</head>", f'<link rel="preload" as="script" href="{main_name}">\n'
                        f'<meta name="fam-release" content="{revision}">\n'
                        f'<script id="fam-update">{watcher}</script>\n</head>')
    manifest = {
        "commit": revision,
        "main": main_name,
        "main_sha256": main_sha,
        "bootstrap": bootstrap_name,
        "bootstrap_sha256": bootstrap_sha,
    }
    # Validate all source inputs above before modifying generated build files.
    (directory / main_name).write_bytes(main)
    (directory / bootstrap_name).write_bytes(bootstrap_bytes)
    bootstrap_path.write_bytes(bootstrap_bytes)
    (directory / "flutter_service_worker.js").write_text(RETIRE_WORKER, encoding="utf-8")
    (directory / "release.json").write_text(json.dumps(manifest, sort_keys=True) + "\n", encoding="utf-8")
    html_path.write_text(html, encoding="utf-8")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("revision")
    args = parser.parse_args()
    print(json.dumps(prepare(args.directory, args.revision), sort_keys=True))


if __name__ == "__main__":
    main()
