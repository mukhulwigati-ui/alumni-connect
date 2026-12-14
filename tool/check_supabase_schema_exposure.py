"""Check that the FAM PostgREST API excludes internal schemas."""

import argparse
import os
from pathlib import Path
import tomllib
from urllib.error import HTTPError
from urllib.request import Request, urlopen
import json

from collect_quota import production_defaults

PROJECTS = {"production": "wkcqdolvkggokbpiyelc", "staging": "gviscddnnosycpolsyvl"}
INTERNAL_SCHEMAS = ("net", "fam_private", "vault")


def configuration(environment):
    if environment == "staging":
        root = Path(__file__).resolve().parents[1]
        config = tomllib.loads((root / "cloudflare/wrangler.media-staging.toml").read_text())
        return config["vars"]["SUPABASE_URL"], config["vars"]["SUPABASE_PUBLISHABLE_KEY"]
    production_defaults()
    return os.environ["FAM_QUOTA_SUPABASE_URL"], os.environ["FAM_QUOTA_PUBLISHABLE_KEY"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("environment", choices=PROJECTS)
    environment = parser.parse_args().environment
    url, key = configuration(environment)
    if url.rstrip("/") != f"https://{PROJECTS[environment]}.supabase.co":
        raise SystemExit("Unexpected destination for the selected FAM environment.")
    if not key.startswith("sb_publishable_"):
        raise SystemExit("A public Supabase publishable key is required.")
    failed = False
    for schema in INTERNAL_SCHEMAS:
        request = Request(
            f"{url.rstrip('/')}/rest/v1/schools?select=id&limit=0",
            headers={"apikey": key, "Accept-Profile": schema},
        )
        try:
            with urlopen(request, timeout=10) as response:
                print(f"{environment} {schema}: unexpected HTTP {response.status}")
        except HTTPError as error:
            with error:
                try:
                    code = json.load(error).get("code")
                except (ValueError, AttributeError):
                    code = None
            if (error.code, code) == (406, "PGRST106"):
                print(f"{environment} {schema}: excluded from Data API")
                continue
            print(f"{environment} {schema}: exclusion unverified (HTTP {error.code})")
        except OSError:
            print(f"{environment} {schema}: exclusion unverified (connection error)")
        failed = True
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
