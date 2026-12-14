"""Read bounded private R2 samples using Cloudflare's S3-compatible API."""

import json
import os
import re
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener
from uuid import UUID

from prepare_legacy_webp import MAX_INPUT


def read_photo(account, post_id):
    """Return (status, bytes) without exposing the object key or image in logs."""
    if not re.fullmatch(r"[0-9a-f]{32}", account):
        raise ValueError("Invalid Cloudflare account ID")
    key = f"posts/{UUID(post_id)}/photo"
    # Keep database credentials and unrelated runner variables out of the CLI.
    env = {name: os.environ[name] for name in (
        "PATH", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY",
    )}
    env.update(
        AWS_EC2_METADATA_DISABLED="true", AWS_MAX_ATTEMPTS="2",
        AWS_RESPONSE_CHECKSUM_VALIDATION="when_required",
    )
    with TemporaryDirectory() as directory:
        path = Path(directory) / "photo"
        result = subprocess.run(
            ["aws", "--no-cli-pager", "--region", "auto", "--endpoint-url",
             f"https://{account}.r2.cloudflarestorage.com", "--cli-connect-timeout", "8",
             "--cli-read-timeout", "15", "s3api", "get-object", "--bucket", "fam-media",
             "--key", key, "--range", f"bytes=0-{MAX_INPUT}", "--output", "json", str(path)],
            capture_output=True, text=True, env=env, timeout=40, check=False,
        )
        if result.returncode:
            # The full provider error may include the private object key.
            error = re.search(r"\((\w+)\) when calling the GetObject operation", result.stderr)
            code = error.group(1) if error else ""
            if code in {"NoSuchKey", "404"}:
                return "unavailable", None
            if code in {"InvalidRange", "416"}:
                return "invalid_size", None
            if code in {"AccessDenied", "InvalidAccessKeyId", "SignatureDoesNotMatch", "403"}:
                raise PermissionError("R2 S3 GetObject rejected the scoped read credentials")
            raise OSError("R2 S3 GetObject failed")
        metadata = json.loads(result.stdout)
        content_range = re.fullmatch(r"bytes 0-(\d+)/(\d+)", metadata.get("ContentRange", ""))
        if not content_range or not metadata.get("ETag"):
            raise OSError("R2 response missing range or object version")
        end, total = map(int, content_range.groups())
        if end != min(total - 1, MAX_INPUT) or path.stat().st_size != end + 1:
            raise OSError("R2 response length does not match range")
        if total > MAX_INPUT:
            return "oversize", None
        return "read", path.read_bytes()


class DenyRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, new_url):
        # Never forward the Cloudflare account token to a redirected URL.
        return None


def read_photo_management_api(account, post_id, token):
    """Read through Cloudflare's documented REST API with the existing token."""
    if not re.fullmatch(r"[0-9a-f]{32}", account):
        raise ValueError("Invalid Cloudflare account ID")
    object_key = quote(f"posts/{UUID(post_id)}/photo", safe="")
    endpoint = f"https://api.cloudflare.com/client/v4/accounts/{account}/r2/buckets/fam-media/objects/{object_key}"
    request = Request(endpoint, headers={
        "Authorization": f"Bearer {token}",
        "Range": f"bytes=0-{MAX_INPUT}",
    })
    try:
        with build_opener(DenyRedirect()).open(request, timeout=15) as response:
            if not response.headers.get("ETag"):
                raise OSError("R2 response missing object version")
            if response.status == 206:
                content_range = re.fullmatch(r"bytes 0-(\d+)/(\d+)", response.headers.get("Content-Range", ""))
                if not content_range:
                    raise OSError("R2 partial response missing content range")
                end, total = map(int, content_range.groups())
                if total > MAX_INPUT:
                    return "oversize", None
                if end != total - 1:
                    raise OSError("R2 returned an incomplete object")
            raw = response.read(MAX_INPUT + 1)
            if response.status == 206 and len(raw) != total:
                raise OSError("R2 response length does not match range")
    except HTTPError as error:
        if error.code in (401, 403):
            raise PermissionError("Cloudflare REST API denied R2 GetObject") from None
        if error.code == 404:
            return "unavailable", None
        if error.code == 416:
            return "invalid_size", None
        raise OSError(f"Cloudflare REST API returned HTTP {error.code}") from None
    if len(raw) > MAX_INPUT:
        return "oversize", None
    return ("read", raw) if raw else ("invalid_size", None)
