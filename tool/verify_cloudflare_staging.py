"""Deploy FAM's staging Worker and verify an R2 preview against staging Supabase."""

import base64
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
from urllib.parse import unquote, urlsplit

from collect_quota import cloudflare, publish, request

PROJECT = "gviscddnnosycpolsyvl"
WORKER = "https://fam-media-staging.mukhulwigati.workers.dev"
BUCKET = "fam-media-staging"
POST = "fb8ee7b7-7b02-4a72-8d4a-42d6538030da"
FIXTURE = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZ0AAAAASUVORK5CYII="
)
WRANGLER = ("npx", "--yes", "wrangler@4.173.1")


def database_environment(uri, root_certificate="/etc/ssl/certs/ca-certificates.crt", *, project=PROJECT):
    db = urlsplit(uri)
    direct = db.hostname == f"db.{project}.supabase.co" and db.username == "postgres"
    pooler = re.fullmatch(r"[a-z0-9.-]+\.pooler\.supabase\.com", db.hostname or "") and (
        db.username == f"postgres.{project}"
    )
    if db.scheme not in ("postgresql", "postgres") or not (direct or pooler) or db.path != "/postgres":
        raise ValueError("Use only the database connection for the expected Supabase project")
    if not db.password or db.port not in (None, 5432):
        raise ValueError("A password and direct or session-pooler port are required")
    return {
        "PATH": os.environ["PATH"],
        "PGHOST": db.hostname,
        "PGPORT": str(db.port or 5432),
        "PGUSER": db.username,
        "PGPASSWORD": unquote(db.password),
        "PGDATABASE": "postgres",
        "PGSSLMODE": "verify-full",
        "PGSSLROOTCERT": str(root_certificate),
        "PGCONNECT_TIMEOUT": "15",
    }


def postgres_root_bundle(directory):
    root_certificate = directory / "postgres-roots.pem"
    root_certificate.write_bytes(
        Path("/etc/ssl/certs/ca-certificates.crt").read_bytes() + b"\n"
        + (Path(__file__).parent / "certs" / "supabase-root-2021.pem").read_bytes()
    )
    return root_certificate


def postgres_failure(stderr):
    details = (stderr or "").lower()
    if "does not match host name" in details:
        return "PostgreSQL certificate hostname does not match the configured Supabase endpoint"
    if any(pattern in details for pattern in (
        "certificate verify failed", "certificate chain", "root certificate",
    )):
        return "PostgreSQL TLS certificate verification failed"
    if any(pattern in details for pattern in (
        "network is unreachable", "connection timed out", "timeout expired",
        "could not translate host name", "connection refused",
    )):
        return "PostgreSQL endpoint is unreachable; use the Supabase Session pooler on port 5432"
    if any(pattern in details for pattern in (
        "password authentication failed", "tenant or user not found",
        "authentication credentials are invalid", "no password supplied",
    )):
        return "Supabase rejected the PostgreSQL connection credentials"
    if "permission denied" in details:
        return "PostgreSQL role lacks access required for staging Vault or retention"
    if "dry-run mode" in details:
        return "Database cleanup is not in dry-run mode"
    if "does not exist" in details:
        return "PostgreSQL schema or function required for staging verification is missing"
    return "PostgreSQL command failed; connection details and SQL output were suppressed"


class PostgresFailure(RuntimeError):
    """A classified PostgreSQL error safe to emit in a public Actions log."""


def query(sql, env):
    result = subprocess.run(
        ["psql", "-XAtq", "-v", "ON_ERROR_STOP=1"], input=sql, text=True,
        env=env, capture_output=True, timeout=45,
    )
    if result.returncode:
        raise PostgresFailure(postgres_failure(result.stderr))
    return result.stdout.strip()


def wrangler(*args):
    subprocess.run(
        (*WRANGLER, *args), capture_output=True, check=True, timeout=120,
        env={key: value for key, value in os.environ.items()
             if key not in ("FAM_STAGING_DATABASE_URL", "FAM_CF_ANALYTICS_TOKEN")}
        | {"WRANGLER_SEND_METRICS": "false"},
    )


def private_bucket(account, token):
    base = f"https://api.cloudflare.com/client/v4/accounts/{account}/r2/buckets/{BUCKET}"
    managed = request(f"{base}/domains/managed", token=token)
    custom = request(f"{base}/domains/custom", token=token)
    if not managed.get("success") or managed["result"]["enabled"] is not False:
        raise RuntimeError("The staging bucket managed domain must be disabled")
    if not custom.get("success") or custom["result"]["domains"] != []:
        raise RuntimeError("The staging bucket must have no custom domains")


def provision_keys(env, worker, ingest_secret=None):
    endpoint = f"{worker}/media/internal/cleanup"
    ingest_value = ("encode(extensions.gen_random_bytes(32), 'hex')" if ingest_secret is None
                    else f"convert_from(decode('{ingest_secret.encode().hex()}', 'hex'), 'UTF8')")
    result = query(f"""
        begin;
        do $$
        declare item text;
        begin
          if (select mode from fam_private.r2_cleanup_settings where singleton for update)
             is distinct from 'dry-run' then
            raise exception 'The database must be in dry-run mode';
          end if;
          foreach item in array array['fam_r2_cleanup_secret', 'fam_r2_quota_secret'] loop
            if not exists (select 1 from vault.secrets where name = item) then
              perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), item);
            end if;
          end loop;
          if not exists (select 1 from vault.secrets where name = 'fam_quota_ingest_secret') then
            perform vault.create_secret({ingest_value}, 'fam_quota_ingest_secret');
          end if;
          if not exists (select 1 from vault.secrets where name = 'fam_r2_cleanup_url') then
            perform vault.create_secret('{endpoint}', 'fam_r2_cleanup_url');
          end if;
        end $$;
        select json_object_agg(name, decrypted_secret) from vault.decrypted_secrets
        where name in ('fam_r2_cleanup_secret','fam_r2_quota_secret','fam_quota_ingest_secret','fam_r2_cleanup_url');
        commit;
    """, env)
    secrets = json.loads(result.splitlines()[-1])
    values = ("fam_r2_cleanup_secret", "fam_r2_quota_secret", "fam_quota_ingest_secret")
    if (secrets.pop("fam_r2_cleanup_url", None) != endpoint or
            any(len(secrets.get(name, "")) < 32 for name in values)):
        raise RuntimeError("Vault settings do not match the expected Worker")
    if ingest_secret is not None and secrets["fam_quota_ingest_secret"] != ingest_secret:
        raise RuntimeError("Existing Vault telemetry key differs from the GitHub secret")
    return secrets


def preview_fixture(env, directory):
    marker = "[FAM STAGING R2 DRY RUN]"
    query(f"""
        insert into public.posts (id, school_id, author_id, body, created_at, photo_attached)
        select '{POST}', m.school_id, m.user_id, '{marker}', now() - interval '31 days', true
        from public.memberships m join auth.users u on u.id=m.user_id
        where m.status='approved' and u.email ~* '@example[.](com|net|org|test)$'
        order by m.school_id, m.user_id limit 1 on conflict (id) do nothing;
    """, env)
    retained = f"select exists (select 1 from public.posts where id='{POST}' and body='{marker}');"
    if query(retained, env) != "t":
        raise RuntimeError("A staging synthetic membership is required")
    fixture = directory / "fixture.png"
    fixture.write_bytes(FIXTURE)
    key = f"{BUCKET}/posts/{POST}/photo"
    wrangler("r2", "object", "put", key, "--remote", "--content-type", "image/png", "--file", str(fixture))
    query("select fam_private.scan_r2_retention();", env)
    dispatch = """
        do $$
        begin
          if (select mode from fam_private.r2_cleanup_settings where singleton for update)
             is distinct from 'dry-run' then
            raise exception 'The staging database must be in dry-run mode';
          end if;
          perform fam_private.dispatch_r2_cleanup();
        end $$;
    """
    for _ in range(12):
        result = query(dispatch + f"""
            select outcome from fam_private.r2_cleanup_batches
            where action='preview' and '{POST}'::uuid=any(post_ids)
            order by sent_at desc limit 1;
        """, env).strip()
        if result == "preview":
            break
        time.sleep(5)
    else:
        raise RuntimeError("No completed preview containing the staging fixture")
    returned = directory / "returned.png"
    wrangler("r2", "object", "get", key, "--remote", "--file", str(returned))
    if returned.read_bytes() != FIXTURE or query(retained, env) != "t":
        raise RuntimeError("The preview modified its synthetic staging fixture")
    print("Verified hosted R2 dry-run. Supabase acknowledged the signed preview and both fixture records remain.", flush=True)


def provider_samples():
    os.environ["FAM_CF_ANALYTICS_TOKEN"] = os.environ.get("FAM_CF_ANALYTICS_TOKEN") or os.environ["CLOUDFLARE_API_TOKEN"]
    os.environ["FAM_CF_ACCOUNT"] = os.environ["CLOUDFLARE_ACCOUNT_ID"]
    now = datetime.now(timezone.utc).replace(microsecond=0)
    month = now.replace(day=1, hour=0, minute=0, second=0)
    return now, cloudflare(now, month, (month + timedelta(days=32)).replace(day=1))


def telemetry(secrets, env):
    os.environ["FAM_QUOTA_INGEST_SECRET"] = secrets["fam_quota_ingest_secret"]
    os.environ["FAM_QUOTA_SUPABASE_URL"] = f"https://{PROJECT}.supabase.co"
    now, samples = provider_samples()
    for sample in samples:
        publish(sample, now)
    if query(f"""
        select count(*) from fam_private.quota_metrics
        where metric in ('worker_requests','r2_class_a','r2_class_b','r2_storage_bytes')
          and observed_at >= '{now.isoformat()}'::timestamptz;
    """, env) != "4":
        raise RuntimeError("Staging did not record all four Cloudflare observations")
    print("All four Cloudflare observations were verified in staging Supabase.", flush=True)


def main(analytics_only=False):
    account = os.environ["CLOUDFLARE_ACCOUNT_ID"]
    token = os.environ["CLOUDFLARE_API_TOKEN"]
    if not re.fullmatch(r"[a-f0-9]{32}", account) or not token:
        raise ValueError("The Cloudflare account ID and staging API token are required")
    step = "private staging R2 bucket"
    try:
        private_bucket(account, token)
        print("Cloudflare confirms the staging bucket has no public domains.", flush=True)
        if analytics_only:
            step = "read-only Cloudflare observations"
            _, samples = provider_samples()
            for metric, amount, _, source in samples:
                print(f"Read Cloudflare observation {metric} ({source}): {amount}", flush=True)
            return 0
        step = "staging database access"
        with TemporaryDirectory() as work:
            directory = Path(work)
            env = database_environment(
                os.environ["FAM_STAGING_DATABASE_URL"], postgres_root_bundle(directory)
            )
            query("select 1;", env)
            print("Connected to staging PostgreSQL with verified TLS.", flush=True)
            step = "staging Vault provisioning"
            secrets = provision_keys(env, WORKER)
            binding_file = directory / "worker.json"
            binding_file.write_text(json.dumps({
                "MEDIA_CLEANUP_SECRET": secrets["fam_r2_cleanup_secret"],
                "MEDIA_QUOTA_SECRET": secrets["fam_r2_quota_secret"],
            }))
            step = "staging Worker deployment"
            wrangler("deploy", "--config", "cloudflare/wrangler.media-staging.toml",
                     "--secrets-file", str(binding_file))
            step = "signed R2 preview"
            preview_fixture(env, directory)
            step = "Cloudflare observations"
            telemetry(secrets, env)
    except PostgresFailure as error:
        print(f"Staging verification failed during {step}. {error}.")
        return 1
    except Exception as error:
        print(f"Staging verification failed during {step} ({type(error).__name__}).")
        return 1
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main(analytics_only=sys.argv[1:] == ["--analytics-only"]))
    except (KeyError, ValueError):
        raise SystemExit("Staging credentials are missing or do not identify the staging project.") from None
