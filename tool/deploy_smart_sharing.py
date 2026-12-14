"""Deploy the existing FAM Worker with three narrowly scoped public routes."""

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
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

SCRIPT = "fam-media-api"
DOMAIN = "famedia.web.id"
ORIGIN = f"https://{DOMAIN}"
MEDIA_HEALTH = "https://fam-media-api.mukhulwigati.workers.dev/media/health"
ROUTES = [f"{DOMAIN}/post/*", f"{DOMAIN}/share-media/*", f"{DOMAIN}/sitemap.xml"]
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


def smoke():
    requests = [
        (ORIGIN + "/sitemap.xml", 200, b"<urlset"),
        (ORIGIN + "/post/00000000-0000-0000-0000-000000000000", 404, b"noindex"),
    ]
    for url, status, text in requests:
        try:
            with build_opener(NoRedirect()).open(url, timeout=8) as response:
                if response.status != status or text not in response.read(1024):
                    return False
        except HTTPError as error:
            if error.code != status or text not in error.read(1024):
                return False
    with build_opener(NoRedirect()).open(MEDIA_HEALTH, timeout=8) as response:
        health = json.load(response)
    return health.get("quota_guard") == 2 and health.get("upload_enabled") is True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    account = os.environ["CF_ACCOUNT"]
    if not re.fullmatch(r"[0-9a-f]{32}", account):
        raise ValueError("Invalid Cloudflare account ID")
    path = f"accounts/{account}/workers/scripts/{SCRIPT}"
    zones = cloud("GET", "zones?" + urlencode({"name": DOMAIN, "account.id": account, "status": "active"}))
    if len(zones) != 1 or zones[0]["name"] != DOMAIN:
        raise ValueError("Active Cloudflare zone is not visible to the release token")
    route_path = f"zones/{zones[0]['id']}/workers/routes"
    routes = {row["pattern"]: row.get("script") for row in cloud("GET", route_path)}
    if any(pattern in routes and routes[pattern] != SCRIPT for pattern in ROUTES):
        raise ValueError("A Smart Sharing route already belongs to a different Worker")
    old_modules = parse_modules(*cloud("GET", path))
    old_settings = metadata(cloud("GET", path + "/settings"))
    print("Existing Worker modules, FCM/R2 bindings and destination routes verified.", flush=True)
    if not args.apply:
        return
    new_modules = dict(old_modules)
    for module in ("media-worker.mjs", NEW_MODULE):
        new_modules[module] = (Path("cloudflare") / module).read_bytes()
    new_settings = {**old_settings, "bindings": [
        *[item for item in old_settings["bindings"] if item["name"] != "FAM_PUBLIC_SHARING"],
        {"name": "FAM_PUBLIC_SHARING", "type": "plain_text", "text": "true"},
    ]}
    created = []
    uploaded = False
    with TemporaryDirectory() as temp:
        directory = Path(temp)
        try:
            if new_modules != old_modules or new_settings != old_settings:
                upload(path, new_modules, new_settings, directory)
                uploaded = True
            for pattern in ROUTES:
                if pattern not in routes:
                    created.append(cloud("POST", route_path, {"pattern": pattern, "script": SCRIPT})["id"])
            for attempt in range(8):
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
            for route in reversed(created):
                try:
                    cloud("DELETE", f"{route_path}/{route}")
                except Exception as error:
                    rollback_failures.append(type(error).__name__)
            if uploaded:
                try:
                    upload(path, old_modules, old_settings, directory)
                except Exception as error:
                    rollback_failures.append(type(error).__name__)
            print("Worker rollback incomplete." if rollback_failures else "Worker rollout reverted.", flush=True)
            raise


if __name__ == "__main__":
    main()
