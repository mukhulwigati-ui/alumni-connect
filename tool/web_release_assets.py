"""Versioned public Flutter assets and bounded retention for Pages rollouts.

This code operates on already-generated public code/assets only. It never
copies uploads, private API responses, auth state, or server configuration.
"""
from __future__ import annotations

from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
import re
from urllib.parse import urljoin
from urllib.request import Request, urlopen

ORIGIN = "https://famedia.web.id/"
MAX_FILES = 500
MAX_BYTES = 50 * 1024 * 1024
KEEP_PREVIOUS = 2
HASH = re.compile(r"[0-9a-f]{64}")
SAFE_ASSET = re.compile(r"releases/[0-9a-f]{64}/(?:assets/[a-zA-Z0-9._+/@-]+|main\.[0-9a-f]{20}\.dart\.js|main\.dart\.js_[0-9]+\.part\.js|main\.dart\.(?:wasm|mjs))")
ROOT_ENTRY = re.compile(r"(?:flutter_bootstrap\.[0-9a-f]{20}\.js|main\.[0-9a-f]{20}\.dart\.js)")


def digest(data: bytes) -> str:
    return sha256(data).hexdigest()


def check_path(name: str) -> None:
    if not isinstance(name, str) or str(PurePosixPath(name)) != name or any(
        part in ("", ".", "..") for part in name.split("/")
    ) or not (SAFE_ASSET.fullmatch(name) or ROOT_ENTRY.fullmatch(name)):
        raise ValueError("Invalid public release asset path")


def bundle(directory: Path, main: bytes, compact_fonts: bytes | None) -> tuple[str, dict[str, bytes]]:
    """Keep root assets untouched. Bundle all generated assets by their hash."""
    files = {str(p.relative_to(directory)): p.read_bytes()
             for p in sorted((directory / "assets").rglob("*")) if p.is_file()}
    if compact_fonts is not None:
        files["assets/FontManifest.json"] = compact_fonts
    parts = sorted(directory.rglob("*.part.js"))
    if any(p.parent != directory or not re.fullmatch(r"main\.dart\.js_[0-9]+\.part\.js", p.name) for p in parts):
        raise ValueError("Unsupported compiler deferred chunk layout")
    files.update({p.name: p.read_bytes() for p in parts})
    files[f"main.{digest(main)[:20]}.dart.js"] = main
    wasm = directory / "main.dart.wasm"
    runtime = directory / "main.dart.mjs"
    wasm_outputs = sorted(p for p in directory.iterdir() if p.name.startswith("main") and p.suffix in (".wasm", ".mjs"))
    if any(p not in (wasm, runtime) for p in wasm_outputs):
        raise ValueError("Unsupported WebAssembly compiler artifact layout")
    if wasm.exists() != runtime.exists():
        raise ValueError("Incomplete WebAssembly runtime pair")
    if wasm.exists():
        wasm_data, runtime_data = wasm.read_bytes(), runtime.read_bytes()
        if not wasm_data.startswith(b"\x00asm") or not runtime_data:
            raise ValueError("Invalid WebAssembly runtime bytes")
        # Keep compiler filenames in a content-addressed directory.
        files.update({"main.dart.wasm": wasm_data, "main.dart.mjs": runtime_data})
    fingerprints = {name: digest(value) for name, value in files.items()}
    identity = digest(json.dumps(fingerprints, sort_keys=True).encode())
    prefix = f"releases/{identity}/"
    result = {prefix+name: value for name, value in files.items()}
    validate_records({name: {"sha256": digest(data), "size": len(data)} for name, data in result.items()})
    return prefix, result


def validate_records(records: dict) -> None:
    if not isinstance(records, dict) or not records or len(records) > MAX_FILES:
        raise ValueError("Invalid public release artifact count")
    total = 0
    for name, record in records.items():
        check_path(name)
        if (not isinstance(record, dict) or set(record) != {"sha256", "size"}
            or not isinstance(record["sha256"], str) or not HASH.fullmatch(record["sha256"])
            or type(record["size"]) != int or not 0 <= record["size"] <= MAX_BYTES):
            raise ValueError("Invalid public release artifact record")
        total += record["size"]
    if total > MAX_BYTES:
        raise ValueError("Public release artifact budget exceeded")


def download(url: str, limit: int) -> bytes:
    request = Request(url, headers={"User-Agent": "FAM release retention",
        "Accept-Encoding": "identity", "Cache-Control": "no-cache"})
    with urlopen(request, timeout=20) as response:
        if response.url != url:
            raise ValueError("Public release asset redirected")
        value = response.read(limit + 1)
    if len(value) > limit:
        raise ValueError("Public release asset exceeds expected size")
    return value


def retain(directory: Path, manifest: dict, fetch=download) -> None:
    """Retain exact files from current and one previous live snapshot.

    The Pages deployment replaces the entire directory. Fetch only narrowly
    allowlisted public compiler outputs and verify byte size/hash before writing.
    Fail closed if the live manifest/assets disagree or exceed the budget.
    """
    previous = json.loads(fetch(urljoin(ORIGIN, f"release.json?retain={manifest['commit']}"), 1024*1024))
    if not re.fullmatch(r"[0-9a-f]{40}", previous.get("commit", "")):
        raise ValueError("Invalid prior release identity")
    snapshots = previous.get("retained", [])
    if not isinstance(snapshots, list) or len(snapshots) > KEEP_PREVIOUS:
        raise ValueError("Invalid prior release retention data")
    old = previous.get("release_files")
    # Legacy web releases have no versioned assets. Only retain their
    # content-addressed entrypoints; their unmodified root assets remain.
    if old is None:
        old = {}
        for key in ("main", "bootstrap"):
            name = previous[key]
            check_path(name)
            if not ROOT_ENTRY.fullmatch(name):
                raise ValueError("Invalid legacy entrypoint")
            value = fetch(urljoin(ORIGIN, name), MAX_BYTES)
            if digest(value) != previous[key+"_sha256"]:
                raise ValueError("Previous entrypoint bytes differ")
            old[name] = {"sha256": digest(value), "size": len(value)}
    current = manifest["release_files"]
    chosen = []
    pending = {}
    seen = {json.dumps(current, sort_keys=True)}
    for records in [old, *snapshots]:
        validate_records(records)
        key = json.dumps(records, sort_keys=True)
        if key in seen:
            continue
        seen.add(key)
        chosen.append(records)
        for name, record in records.items():
            check_path(name)
            if name in current:
                if current[name] != record:
                    raise ValueError("Retained asset collides with current release")
                continue
            if name in pending:
                if digest(pending[name]) != record["sha256"] or len(pending[name]) != record["size"]:
                    raise ValueError("Retained snapshots disagree")
                continue
            value = fetch(urljoin(ORIGIN, name), record["size"])
            if digest(value) != record["sha256"] or len(value) != record["size"]:
                raise ValueError("Previous public release asset bytes differ")
            pending[name] = value
        if len(chosen) >= KEEP_PREVIOUS:
            break
    for name, value in pending.items():
        path = directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(value)
    manifest["retained"] = chosen
