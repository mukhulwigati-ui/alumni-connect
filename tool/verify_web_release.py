"""Check the bytes served by the public site, not just GitHub deployment status."""

import argparse
import hashlib
import json
from pathlib import PurePosixPath
import re
import time
from urllib.parse import urljoin
from urllib.request import Request, urlopen

try:
    from tool.web_release_assets import validate_records
except ModuleNotFoundError:
    from web_release_assets import validate_records

ORIGIN = "https://famedia.web.id/"


def download(url: str) -> bytes:
    request = Request(url, headers={"User-Agent": "FAM release verification", "Accept-Encoding": "identity"})
    with urlopen(request, timeout=20) as response:
        return response.read()


def verify(revision: str, fetch=download) -> str:
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full Git commit SHA")
    # Fetch the actual home page (not a cache-busting variant) to catch a
    # stale CDN shell. Fetch the manifest with a unique release query.
    index = fetch(ORIGIN).decode("utf-8")
    if f'name="fam-release" content="{revision}"' not in index:
        raise RuntimeError("Public HTML has not advanced to the expected release")
    manifest = json.loads(fetch(urljoin(ORIGIN, f"release.json?release={revision}")))
    if manifest.get("commit") != revision:
        raise RuntimeError("Public release manifest has not advanced")
    prefix = manifest.get("asset_base", "")
    if prefix and not re.fullmatch(r"releases/[0-9a-f]{64}/", prefix):
        raise RuntimeError("Invalid versioned asset prefix")
    patterns = {
        "main": re.escape(prefix) + r"main\.([0-9a-f]{20})\.dart\.js",
        "bootstrap": r"flutter_bootstrap\.([0-9a-f]{20})\.js",
    }
    files = {}
    for key, pattern in patterns.items():
        name = manifest[key]
        sha = manifest[key + "_sha256"]
        match = re.fullmatch(pattern, name)
        if not match or not re.fullmatch(r"[0-9a-f]{64}", sha) or match.group(1) != sha[:20]:
            raise RuntimeError(f"Invalid {key} release fingerprint")
        if str(PurePosixPath(name)) != name:
            raise RuntimeError("Invalid asset path")
        data = fetch(urljoin(ORIGIN, name))
        if hashlib.sha256(data).hexdigest() != sha:
            raise RuntimeError(f"Public {key} bytes differ from release manifest")
        files[key] = data
    if f'src="{manifest["bootstrap"]}"' not in index or manifest["main"].encode() not in files["bootstrap"]:
        raise RuntimeError("Public entrypoints do not reference the verified bundle")
    if f'<link rel="preload" as="script" href="{manifest["main"]}">' not in index:
        raise RuntimeError("Public HTML does not preload the verified main entrypoint")
    if "web_font_manifest_sha256" in manifest:
        expected = manifest["web_font_manifest_sha256"]
        if not re.fullmatch(r"[0-9a-f]{64}", expected):
            raise RuntimeError("Invalid web font manifest fingerprint")
        fonts = fetch(urljoin(ORIGIN, prefix + "assets/FontManifest.json"))
        if hashlib.sha256(fonts).hexdigest() != expected:
            raise RuntimeError("Public font manifest differs from verified release")
    if prefix:
        if f'assetBase:"/{prefix}"'.encode() not in files["bootstrap"]:
            raise RuntimeError("Public bootstrap assetBase differs")
        snapshots = [manifest["release_files"], *manifest.get("retained", [])]
        if len(snapshots) > 3:
            raise RuntimeError("Too many retained releases")
        for records in snapshots:
            validate_records(records)
            for name, record in records.items():
                value = fetch(urljoin(ORIGIN, name))
                if len(value) != record["size"] or hashlib.sha256(value).hexdigest() != record["sha256"]:
                    raise RuntimeError("Public release artifact differs: " + name)
    return f"Public FAMEDIA HTML, bootstrap and main bundle verified for {revision}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision")
    args = parser.parse_args()
    for attempt in range(8):
        try:
            print(verify(args.revision), flush=True)
            return
        except Exception as error:
            # Provider propagation may take a few seconds; bounded retry.
            print(f"Release verification attempt {attempt + 1}: {type(error).__name__}: {error}", flush=True)
            if attempt == 7:
                raise SystemExit("Public release verification failed") from None
            time.sleep(10)


if __name__ == "__main__":
    main()
