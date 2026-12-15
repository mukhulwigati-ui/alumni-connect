"""Emit the reviewed community batch as one PostgreSQL transaction."""

import argparse
from pathlib import Path
import re
import sys

BASELINE = "202612120009"
MIGRATIONS = Path(__file__).resolve().parents[1] / "supabase" / "migrations"
TRANSACTION = re.compile(r"(?:\s*--[^\n]*\n)*\s*begin;\s*(.*)\s*commit;\s*", re.DOTALL | re.IGNORECASE)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--after", default=BASELINE, help="Version of the last migration already present")
    args = parser.parse_args()
    if not args.after.isascii() or not args.after.isdecimal():
        parser.error("--after must be a numeric migration version")

    output = ["begin;"]
    versions = set()
    for path in sorted(MIGRATIONS.glob("*.sql")):
        version = path.name.split("_", 1)[0]
        if version <= args.after:
            continue
        if version in versions:
            parser.error(f"Duplicate migration version {version}")
        versions.add(version)
        statement = TRANSACTION.fullmatch(path.read_text(encoding="utf-8"))
        if statement is None:
            parser.error(f"Expected a transactional migration: {path.name}")
        output += [f"-- {path.name}", statement[1].rstrip()]
    if not versions:
        parser.error("No migrations matched")
    output.append("commit;")
    sys.stdout.write("\n\n".join(output) + "\n")


if __name__ == "__main__":
    main()
