"""Prepare and verify a bounded batch from a private image export."""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
from tempfile import NamedTemporaryFile

from PIL import Image, ImageChops, ImageOps, ImageStat

TARGETS = {
    "avatar": ((512, 512), 50_000),
    "banner": ((1500, 500), 150_000),
    "post": ((1440, 1440), 200_000),
    "umkm": ((1440, 1440), 300_000),
}
Image.MAX_IMAGE_PIXELS = 16_777_216
MAX_INPUT = 8 * 1024 * 1024


def digest(data):
    return hashlib.sha256(data).hexdigest()


def comparable(image):
    rgba = image.convert("RGBA")
    preview = Image.new("RGBA", rgba.size, "white")
    preview.alpha_composite(rgba)
    return preview.convert("RGB")


def convert(original, kind):
    dimensions, target = TARGETS[kind]
    with Image.open(io.BytesIO(original), formats=["JPEG", "PNG", "WEBP"]) as image:
        if getattr(image, "is_animated", False):
            return None
        source_size = ImageOps.exif_transpose(image).size
        if image.format == "WEBP" and len(original) <= target and all(
            actual <= maximum for actual, maximum in zip(source_size, dimensions)
        ):
            return None
        source = ImageOps.exif_transpose(image).convert("RGBA")
    source.thumbnail(dimensions, Image.Resampling.LANCZOS)
    reference = comparable(source)
    for quality in (86, 78, 70, 62, 54):
        encoded = io.BytesIO()
        source.save(encoded, format="WEBP", quality=quality, method=6, exact=True)
        output = encoded.getvalue()
        if len(output) >= len(original) or len(output) > target:
            continue
        with Image.open(io.BytesIO(output), formats=["WEBP"]) as candidate:
            candidate.load()
            if candidate.size != source.size:
                continue
            differences = ImageStat.Stat(ImageChops.difference(reference, comparable(candidate))).mean
            if max(differences) <= 10:
                return output, candidate.size
    return None


def private_write(path, content):
    with NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        staged = Path(temporary.name)
        try:
            temporary.write(content)
            temporary.flush()
            os.fsync(temporary.fileno())
            os.replace(staged, path)
        finally:
            staged.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="JSONL with kind, source, remote_key and source_version")
    parser.add_argument("output", type=Path, help="New private batch directory")
    parser.add_argument("--limit", type=int, default=20)
    args = parser.parse_args()
    if not 1 <= args.limit <= 100:
        parser.error("--limit must be between 1 and 100")
    args.output.mkdir(mode=0o700, parents=False, exist_ok=False)
    results = []
    with args.manifest.open() as manifest:
        for _, line in zip(range(args.limit), manifest):
            entry = json.loads(line)
            record = {key: entry[key] for key in ("kind", "remote_key", "source_version")}
            source_path = args.manifest.parent / entry["source"]
            if entry["kind"] not in TARGETS or not entry["source_version"]:
                raise ValueError("Invalid image kind or missing source version")
            try:
                with source_path.open("rb") as source:
                    original = source.read(MAX_INPUT + 1)
                converted = convert(original, entry["kind"]) if len(original) <= MAX_INPUT else None
            except (OSError, ValueError, Image.DecompressionBombError):
                record["status"] = "unreadable"
            else:
                record["status"] = "keep-original"
                if converted:
                    output, dimensions = converted
                    name = f"{digest(output)}.webp"
                    private_write(args.output / name, output)
                    record.update(status="verified-candidate", candidate=name, dimensions=dimensions,
                        source_sha256=digest(original), candidate_sha256=digest(output),
                        source_bytes=len(original), candidate_bytes=len(output))
            results.append(record)
    lines = "".join(json.dumps(record) + "\n" for record in results)
    private_write(args.output / "results.jsonl", lines.encode())
    print(f"{sum(record['status'] == 'verified-candidate' for record in results)}/{len(results)} verified candidates")


if __name__ == "__main__":
    main()
