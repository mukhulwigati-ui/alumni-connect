"""Provision production Vault and publish telemetry before swapping the media module."""

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import sys

from collect_quota import cloudflare, production_defaults, publish
from verify_cloudflare_staging import (
    PostgresFailure, database_environment, postgres_root_bundle, provision_keys, query,
)

PROJECT = "wkcqdolvkggokbpiyelc"
WORKER = "https://fam-media-api.mukhulwigati.workers.dev"


def main(directory):
    step = "production configuration"
    try:
        production_defaults()
        if os.environ["FAM_QUOTA_SUPABASE_URL"] != f"https://{PROJECT}.supabase.co":
            raise ValueError("The collector must target the production Supabase project")
        ingest = os.environ["FAM_QUOTA_INGEST_SECRET"]
        if len(ingest) < 32 or not os.getenv("FAM_CF_ANALYTICS_TOKEN"):
            raise ValueError("The production ingest secret and Cloudflare analytics token are required")

        step = "production PostgreSQL access"
        env = database_environment(
            os.environ["FAM_PRODUCTION_DATABASE_URL"], postgres_root_bundle(directory), project=PROJECT
        )
        query("select 1;", env)
        step = "production Vault provisioning"
        secrets = provision_keys(env, WORKER, ingest_secret=ingest)

        step = "initial Cloudflare telemetry"
        now = datetime.now(timezone.utc).replace(microsecond=0)
        month = now.replace(day=1, hour=0, minute=0, second=0)
        for sample in cloudflare(now, month, (month + timedelta(days=32)).replace(day=1)):
            publish(sample, now)
        if query(f"""
            select count(*) from fam_private.quota_metrics
            where metric in ('worker_requests','r2_class_a','r2_class_b','r2_storage_bytes')
              and observed_at >= '{now.isoformat()}'::timestamptz;
        """, env) != "4" or query("select fam_private.effective_quota('media_write');", env) not in ("0", "1", "2"):
            raise RuntimeError("Production observations did not verify or would immediately restrict media")

        (directory / "quota-bindings.json").write_text(json.dumps({
            "MEDIA_CLEANUP_SECRET": secrets["fam_r2_cleanup_secret"],
            "MEDIA_QUOTA_SECRET": secrets["fam_r2_quota_secret"],
        }))
        print("Verified all four production observations before Worker cutover.", flush=True)
    except PostgresFailure as error:
        print(f"Production readiness failed during {step}. {error}.")
        return 1
    except Exception as error:
        print(f"Production readiness failed during {step} ({type(error).__name__}).")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(Path(sys.argv[1])))
