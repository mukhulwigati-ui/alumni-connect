"""Compose the media routes with a downloaded single-module FAM Worker."""

import argparse
import email
import email.policy
from pathlib import Path
import re
import shutil


def worker_source(headers: Path, body: Path) -> bytes:
    content_type = next(
        (line.partition(":")[2].strip() for line in reversed(headers.read_text().splitlines())
         if line.lower().startswith("content-type:")),
        "",
    )
    if not content_type.startswith("multipart/"):
        raise ValueError("Expected the Worker export in multipart module format")
    message = email.message_from_bytes(
        f"Content-Type: {content_type}\r\nMIME-Version: 1.0\r\n\r\n".encode() + body.read_bytes(),
        policy=email.policy.default,
    )
    modules = list(message.iter_parts())
    if len(modules) != 1:
        raise ValueError("Expected the existing single-module Worker")
    code = modules[0].get_payload(decode=True)
    if not code or b"/push/send" not in code or not re.search(rb"\bexport\s+default\b", code):
        raise ValueError("Existing Worker entry or FCM route is missing")
    return code


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("headers", type=Path)
    parser.add_argument("body", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    code = worker_source(args.headers, args.body)
    args.output.mkdir(mode=0o700)
    (args.output / "legacy-worker.mjs").write_bytes(code)
    (args.output / "worker.mjs").write_text(
        "import legacy from './legacy-worker.mjs';\n"
        "import { withPhotoMedia } from './media-worker.mjs';\n\n"
        "export default withPhotoMedia(legacy);\n",
        encoding="utf-8",
    )
    cloudflare = Path(__file__).resolve().parents[1] / "cloudflare"
    for name in ("media.mjs", "media-worker.mjs", "public-sharing.mjs", "wrangler.toml"):
        shutil.copyfile(cloudflare / name, args.output / name)


if __name__ == "__main__":
    main()
