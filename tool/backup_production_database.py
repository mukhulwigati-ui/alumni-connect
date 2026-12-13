"""Create an owner-encrypted logical backup and rehearse restoring the schools table."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import time

from verify_cloudflare_staging import database_environment, postgres_root_bundle

PROJECT = "wkcqdolvkggokbpiyelc"
POSTGRES_IMAGE = "postgres:17-alpine"


def run(args, **kwargs):
    return subprocess.run(args, check=True, stderr=subprocess.PIPE, timeout=180, **kwargs)


def dump_database(work, env, archive):
    env["PGOPTIONS"] = "-c default_transaction_read_only=on -c statement_timeout=120000"
    credentials = ["--env=" + name for name in env if name.startswith("PG") and name != "PGSSLROOTCERT"]
    with archive.open("xb") as destination:
        run(
            ["docker", "run", "--rm", "--network", "host", *credentials,
             "--mount", f"type=bind,source={work},target=/backup,readonly",
             "--env=PGSSLROOTCERT=/backup/postgres-roots.pem", POSTGRES_IMAGE,
             "pg_dump", "--no-password", "--format=custom", "--lock-wait-timeout=5s",
             "--schema=public", "--schema=auth", "--schema=storage",
             "--schema=fam_private", "--strict-names"],
            env=os.environ | env, stdout=destination,
        )


def verify_archive(archive):
    mount = ["--mount", f"type=bind,source={archive.parent},target=/backup,readonly"]
    docker = ["docker", "run", "--rm", "--network", "none", *mount, POSTGRES_IMAGE]
    source = f"/backup/{archive.name}"
    listing = run([*docker, "pg_restore", "--list", source], capture_output=False,
                  stdout=subprocess.PIPE, text=True).stdout
    for item in ("public schools", "public memberships", "public posts", "auth users", "storage objects"):
        if not re.search(r" TABLE DATA " + re.escape(item) + r" ", listing):
            raise RuntimeError("An expected application table is missing from the backup")
    run([*docker, "pg_restore", "--file=/dev/null", source], stdout=subprocess.DEVNULL)

    container = run(
        ["docker", "run", "--detach", "--rm", "--network", "none", *mount,
         "--env=POSTGRES_HOST_AUTH_METHOD=trust", POSTGRES_IMAGE],
        stdout=subprocess.PIPE, text=True,
    ).stdout.strip()
    try:
        for _ in range(30):
            ready = subprocess.run(
                ["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5,
            )
            if ready.returncode == 0:
                break
            time.sleep(1)
        else:
            raise RuntimeError("The isolated restore database did not start")
        run(["docker", "exec", container, "pg_restore", "--exit-on-error", "--no-owner",
             "--no-privileges", "--dbname=postgres", "--username=postgres",
             "--schema=public", "--table=schools", source], stdout=subprocess.DEVNULL)
        result = run(
            ["docker", "exec", container, "psql", "-XAt", "-U", "postgres", "-c",
             "select exists (select 1 from public.schools);"],
            stdout=subprocess.PIPE, text=True,
        )
        if result.stdout.strip() != "t":
            raise RuntimeError("The restored schools table contains no rows")
    finally:
        subprocess.run(["docker", "stop", container], stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL, timeout=20, check=False)


def encrypt_archive(archive, output, recipient):
    encrypted = output / "fam-production.dump.age"
    with encrypted.open("xb") as destination:
        run(["age", "--encrypt", "--recipient", recipient, str(archive)], stdout=destination)
    with encrypted.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    (output / "SHA256SUMS").write_text(f"{digest}  {encrypted.name}\n", encoding="ascii")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("output", type=Path)
    options = args.parse_args()
    os.umask(0o077)
    try:
        recipient = os.environ["FAM_BACKUP_AGE_RECIPIENT"].strip()
        if not re.fullmatch(r"(?:age1[0-9a-z]{58}|age1pq1[0-9a-z]{1000,3000})", recipient):
            raise ValueError("An owner-controlled age public key is required")
        with TemporaryDirectory() as directory:
            work = Path(directory)
            with TemporaryDirectory() as probe:
                empty = Path(probe) / "empty"
                empty.touch()
                run(["age", "--encrypt", "--recipient", recipient, str(empty)],
                    stdout=subprocess.DEVNULL)
            env = database_environment(
                os.environ["FAM_PRODUCTION_DATABASE_URL"], postgres_root_bundle(work), project=PROJECT
            )
            archive = work / "fam-production.dump"
            dump_database(work, env, archive)
            verify_archive(archive)
            options.output.mkdir(mode=0o700, exist_ok=False)
            encrypt_archive(archive, options.output, recipient)
    except (KeyError, ValueError, OSError, RuntimeError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Backup stopped ({type(error).__name__}). No dump was published.") from None
    print("Archive decoded, schools restored in isolation, and encrypted backup checksummed.")


if __name__ == "__main__":
    main()
