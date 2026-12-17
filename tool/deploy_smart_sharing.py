"""Deploy and verify Smart Sharing on the existing FAM Worker."""

import argparse
import email
import email.policy
import json
import os
import re
import subprocess
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener

SCRIPT = "fam-media-api"
ORIGIN = "https://fam-media-api.mukhulwigati.workers.dev"
MEDIA_HEALTH = ORIGIN + "/media/health"
OLD_MODULES = {"worker.mjs", "legacy-worker.mjs", "media-worker.mjs", "media.mjs"}
NEW_MODULE = "public-sharing.mjs"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        return None


def cloud(method, path, data=None):
    body = json.dumps(data).encode() if data is not None else None
    try:
        with build_opener(NoRedirect()).open(Request(
            "https://api.cloudflare.com/client/v4/" + path, data=body, method=method,
            headers={"Authorization": f"Bearer {os.environ['CF_TOKEN']}", "Content-Type": "application/json"},
        ), timeout=20) as response:
            raw = response.read()
            content_type = response.headers["Content-Type"]
    except HTTPError as error:
        raise RuntimeError(f"Cloudflare {method} returned HTTP {error.code}") from None
    if content_type.startswith("multipart/"):
        return content_type, raw
    payload = json.loads(raw)
    if not payload["success"]:
        raise RuntimeError("Cloudflare returned an unsuccessful response")
    return payload["result"]


def parse_modules(content_type, raw):
    message = email.message_from_bytes(
        ("Content-Type: " + content_type + "\r\nMIME-Version: 1.0\r\n\r\n").encode() + raw,
        policy=email.policy.default,
    )
    result = {}
    for part in message.iter_parts():
        name = part.get_param("name", header="content-disposition") or part.get_filename()
        if not name:
            name = part.get("Content-ID", "").strip("<>")
        if name in result or name not in OLD_MODULES | {NEW_MODULE}:
            raise ValueError("Unexpected production module layout")
        result[name] = part.get_payload(decode=True)
    if set(result) not in (OLD_MODULES, OLD_MODULES | {NEW_MODULE}) or b"/push/send" not in result["legacy-worker.mjs"]:
        raise ValueError("Existing push and media modules could not be verified")
    return result


def metadata(settings):
    original = {item["name"]: item for item in settings["bindings"]}
    if original.get("MEDIA_BUCKET", {}).get("bucket_name") != "fam-media":
        raise ValueError("Unexpected R2 binding")
    for secret in ("FIREBASE_SERVICE_ACCOUNT", "PUSH_WEBHOOK_SECRET", "MEDIA_QUOTA_SECRET"):
        if original.get(secret, {}).get("type") != "secret_text":
            raise ValueError(f"Missing protected binding {secret}")
    bindings = []
    for item in original.values():
        kind = item["type"]
        if kind == "secret_text":
            bindings.append({"name": item["name"], "type": "inherit"})
        elif kind in {"plain_text", "r2_bucket"}:
            bindings.append({key: item[key] for key in ("name", "type", "text", "bucket_name", "jurisdiction") if key in item})
        else:
            raise ValueError("Unsupported live binding type")
    return {
        "main_module": "worker.mjs",
        "compatibility_date": settings["compatibility_date"],
        "compatibility_flags": settings.get("compatibility_flags", []),
        "keep_bindings": ["secret_text"],
        "bindings": bindings,
    }


def upload(path, source, config, directory):
    for name, body in source.items():
        (directory / name).write_bytes(body)
        subprocess.run(["node", "--check", str(directory / name)], check=True, capture_output=True)
    (directory / "metadata.json").write_text(json.dumps(config))
    # Pass authorization through curl's input configuration rather than argv.
    token = os.environ["CF_TOKEN"]
    if not re.fullmatch(r"[A-Za-z0-9_-]+", token):
        raise ValueError("Unexpected Cloudflare API token format")
    command = ["curl", "--silent", "--fail", "--max-time", "30", "--config", "-",
               "--request", "PUT", "--form", "metadata=@metadata.json;type=application/json"]
    for name in source:
        command.extend(["--form", f"{name}=@{name};type=application/javascript+module"])
    command.append("https://api.cloudflare.com/client/v4/" + path)
    result = subprocess.run(command, input=f'header = "Authorization: Bearer {token}"\n',
                            cwd=directory, check=True, capture_output=True, text=True)
    if not json.loads(result.stdout)["success"]:
        raise RuntimeError("Worker upload was rejected")


def verify_public_rpc(settings):
    """Check the actual live public binding through the Data API before upload."""
    bindings = {item["name"]: item for item in settings["bindings"]}
    url = bindings.get("SUPABASE_URL", {}).get("text", "").rstrip("/")
    key = bindings.get("SUPABASE_PUBLISHABLE_KEY", {}).get("text", "")
    if url != "https://wkcqdolvkggokbpiyelc.supabase.co":
        raise RuntimeError("Production Supabase URL binding is not the expected project")
    if not key:
        print("Public API key binding is not readable; live RPC probe deferred to Worker smoke checks.", flush=True)
        return
    # Never print credentials, returned posts, or backend error messages.
    # Before migration 20261217170000 this RPC answers the publishable key with a
    # list; afterwards it must refuse it (42501). Both prove the Data API is up.
    # The signed path is verified end-to-end by smoke() through the Worker.
    name = "fam_public_status_sitemap"
    request = Request(url + "/rest/v1/rpc/" + name, data=b"{}", method="POST",
                      headers={"apikey": key, "Content-Type": "application/json"})
    try:
        with smoke_opener().open(request, timeout=15) as response:
            rows = json.load(response)
    except HTTPError as error:
        try:
            detail = json.loads(error.read(4096))
            code = str(detail.get("code", "unknown"))
        except (ValueError, AttributeError):
            code = "unknown"
        if error.code in (401, 403) and code == "42501":
            print(f"Production RPC {name}: direct access closed, as expected", flush=True)
            return
        if not re.fullmatch(r"PGRST[0-9]{3}|[A-Z0-9]{5}", code):
            code = "unknown"
        raise RuntimeError(f"Production RPC {name}: HTTP {error.code}, code {code}") from None
    if not isinstance(rows, list):
        raise RuntimeError(f"Unexpected production RPC result: {name}")
    print(f"Production RPC {name}: reachable; direct access is NOT closed yet", flush=True)


def preserve_subdomain(path, original):
    """Restore only the pre-existing workers.dev routing settings."""
    current = cloud("GET", path + "/subdomain")
    keys = ("enabled", "previews_enabled")
    desired = {key: original[key] for key in keys}
    if any(current.get(key) != desired[key] for key in keys):
        cloud("POST", path + "/subdomain", desired)
        verified = cloud("GET", path + "/subdomain")
        if any(verified.get(key) != desired[key] for key in keys):
            raise RuntimeError("Worker subdomain settings could not be restored")
        print("Restored existing workers.dev routing configuration.", flush=True)


def smoke_opener():
    # Match the already successful production curl preflight's HTTP identity.
    opener = build_opener(NoRedirect())
    opener.addheaders = [("User-Agent", "curl/8.0.1"), ("Accept", "*/*")]
    return opener


def check_endpoint(opener, url, status, marker):
    try:
        response = opener.open(f"{url}?check={time.time_ns()}", timeout=8)
    except HTTPError as error:
        response = error
    with response:
        # Cloudflare can prepend a managed robots policy before the origin's
        # sitemap directive. Permit a bounded read large enough for both.
        body = response.read(16 * 1024)
        matched = response.status == status and marker in body
        if not matched:
            print(f"Smoke {url}: HTTP {response.status}, expected {status}, marker present={marker in body}", flush=True)
        return matched


def smoke():
    checks = (
        ("sitemap", ORIGIN + "/sitemap.xml", 200, b"<urlset"),
        ("robots", ORIGIN + "/robots.txt", 200, b"Sitemap:"),
        ("Android association", ORIGIN + "/.well-known/assetlinks.json", 200, b"id.alumniconnect.alumni_connect"),
        ("private post", ORIGIN + "/post/00000000-0000-0000-0000-000000000000", 404, b"noindex"),
    )
    opener = smoke_opener()
    failed = []
    for name, url, status, marker in checks:
        try:
            if not check_endpoint(opener, url, status, marker):
                failed.append(name)
        except OSError as error:
            print(f"Smoke {name}: {type(error).__name__}", flush=True)
            failed.append(name)
    try:
        with opener.open(MEDIA_HEALTH, timeout=8) as response:
            health = json.load(response)
        if health.get("quota_guard") != 2 or health.get("upload_enabled") is not True:
            failed.append("private media")
    except (OSError, ValueError) as error:
        print(f"Smoke private media: {type(error).__name__}, HTTP {getattr(error, 'code', 'n/a')}", flush=True)
        failed.append("private media")
    if failed:
        print("Worker smoke checks pending: " + ", ".join(failed), flush=True)
    return not failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    account = os.environ["CF_ACCOUNT"]
    if not re.fullmatch(r"[0-9a-f]{32}", account):
        raise ValueError("Invalid Cloudflare account ID")
    path = f"accounts/{account}/workers/scripts/{SCRIPT}"
    fingerprint = os.environ["FAM_ANDROID_CERT_SHA256"].replace(":", "").upper()
    if not re.fullmatch(r"[A-F0-9]{64}", fingerprint):
        raise ValueError("Distribution certificate fingerprint required")
    old_modules = parse_modules(*cloud("GET", path))
    live_settings = cloud("GET", path + "/settings")
    old_settings = metadata(live_settings)
    old_subdomain = cloud("GET", path + "/subdomain")
    if old_subdomain.get("enabled") is not True or not isinstance(old_subdomain.get("previews_enabled"), bool):
        raise RuntimeError("Existing workers.dev route is disabled or cannot be verified; inspect Cloudflare routing before deployment")
    # Use the same HTTP client before and after upload to identify pre-existing denial.
    with smoke_opener().open(MEDIA_HEALTH, timeout=8) as response:
        health = json.load(response)
    if health.get("quota_guard") != 2 or health.get("upload_enabled") is not True:
        raise RuntimeError("Existing Worker health failed before upload")
    print("Existing Worker modules, FCM/R2 bindings and signing fingerprint verified.", flush=True)
    if not args.apply:
        return
    verify_public_rpc(live_settings)
    new_modules = dict(old_modules)
    for module in ("media-worker.mjs", "media.mjs", NEW_MODULE):
        new_modules[module] = (Path("cloudflare") / module).read_bytes()
    new_settings = {**old_settings, "bindings": [
        *[item for item in old_settings["bindings"] if item["name"] not in
          {"FAM_PUBLIC_SHARING", "FAM_ANDROID_CERT_SHA256"}],
        {"name": "FAM_PUBLIC_SHARING", "type": "plain_text", "text": "true"},
        {"name": "FAM_ANDROID_CERT_SHA256", "type": "plain_text", "text": fingerprint},
    ]}
    uploaded = False
    with TemporaryDirectory() as temp:
        directory = Path(temp)
        try:
            if new_modules != old_modules or new_settings != old_settings:
                # The provider may accept an upload even if its response times out.
                uploaded = True
                upload(path, new_modules, new_settings, directory)
                preserve_subdomain(path, old_subdomain)
            for _ in range(8):
                try:
                    if smoke():
                        print("Worker public routes and existing private media health passed.", flush=True)
                        return
                except OSError:
                    pass
                time.sleep(4)
            raise RuntimeError("Production route smoke checks did not pass")
        except Exception:
            rollback_failures = []
            if uploaded:
                try:
                    upload(path, old_modules, old_settings, directory)
                    preserve_subdomain(path, old_subdomain)
                except Exception as error:
                    rollback_failures.append(type(error).__name__)
            print("Worker rollback incomplete." if rollback_failures else "Worker rollout reverted.", flush=True)
            raise


if __name__ == "__main__":
    main()

