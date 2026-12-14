"""Exercise signed deletion on private staging R2 with disposable synthetic keys."""

from datetime import datetime, timezone
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import time
import tomllib
from uuid import uuid4

from verify_cloudflare_staging import (
    BUCKET, FIXTURE, PostgresFailure, database_environment, postgres_root_bundle,
    private_bucket, provision_keys, query, wrangler as run_wrangler, WORKER,
)

ENDPOINT = f"{WORKER}/media/internal/cleanup"
JOB = "fam-r2-cleanup-dispatch"


def wrangler(*args):
    try:
        run_wrangler(*args)
    except subprocess.CalledProcessError as error:
        # Keep credential-bearing stderr private. Only emit known diagnostic categories.
        details = ((error.stdout or b"") + (error.stderr or b"")).lower()
        action = " ".join(args[:3] if args[0] == "r2" else args[:1])
        codes = re.findall(rb"\[code: ([0-9]+)\]", details)
        code = f", Cloudflare code {codes[0].decode()}" if codes else ""
        category = next((label for needle, label in (
            (b"authentication error", "authentication"),
            (b"permission", "permission"),
            (b"unknown argument", "unknown argument"),
            (b"does not exist", "not found"),
            (b"not found", "not found"),
            (b"config", "configuration"),
        ) if needle in details), "command failed")
        if action == "r2 object get" and category == "not found":
            raise
        raise RuntimeError(f"{action}: {category}{code}") from None


def send(env, batch, post, secret):
    stamp = str(int(datetime.now(timezone.utc).timestamp()))
    payload = json.dumps({"batch": batch, "action": "delete", "ids": [post]}, separators=(",", ":"))
    signature = hmac.new(
        secret.encode(), f"fam-r2-cleanup-v2\n{stamp}\n{payload}".encode(), hashlib.sha256,
    ).hexdigest()
    body = json.dumps({"payload": payload}).encode().hex()
    headers = json.dumps({
        "Content-Type": "application/json", "X-FAM-Timestamp": stamp, "X-FAM-Signature": signature,
    }).encode().hex()
    request_id = int(query(f"""
        select net.http_post(url := '{ENDPOINT}', timeout_milliseconds := 20000,
          headers := convert_from(decode('{headers}', 'hex'), 'UTF8')::jsonb,
          body := convert_from(decode('{body}', 'hex'), 'UTF8')::jsonb);
    """, env))
    for _ in range(15):
        response = query(f"""
            select json_build_array(status_code,
              case when pg_input_is_valid(content, 'jsonb') then content::jsonb end)
            from net._http_response where id = {request_id};
        """, env)
        if response:
            return tuple(json.loads(response))
        time.sleep(2)
    raise RuntimeError("No staging pg_net cleanup response")


def deploy(directory, object_key, keys):
    base = Path("cloudflare")
    source = directory / "media.mjs"
    source.write_bytes((base / "media.mjs").read_bytes())
    (directory / "media-worker.mjs").write_bytes((base / "media-worker.mjs").read_bytes())
    (directory / "public-sharing.mjs").write_bytes((base / "public-sharing.mjs").read_bytes())
    entry = directory / "entry.mjs"
    entry.write_text(
        "import normal from './media-worker.mjs';\n"
        "import { handleMedia } from './media.mjs';\n"
        "export default { fetch(request, env, ctx) {\n"
        "  if (new URL(request.url).pathname !== '/media/internal/cleanup') return normal.fetch(request, env, ctx);\n"
        "  const MEDIA_BUCKET = {async delete(keys) {\n"
        f"    if (keys.length !== 1 || keys[0] !== {json.dumps(object_key)}) throw Error('Fixture only');\n"
        "    await env.MEDIA_BUCKET.delete(keys);\n"
        "  }};\n"
        "  return handleMedia(request, {...env, MEDIA_BUCKET});\n"
        "} };\n"
    )
    config = tomllib.loads((base / "wrangler.media-staging.toml").read_text())
    config["main"] = entry.name
    config["vars"]["MEDIA_CLEANUP_DELETE"] = "true"
    config_path = directory / "wrangler.json"
    config_path.write_text(json.dumps(config))
    secrets_path = directory / "secrets.json"
    secrets_path.write_text(json.dumps({
        "MEDIA_CLEANUP_SECRET": keys["fam_r2_cleanup_secret"],
        "MEDIA_QUOTA_SECRET": keys["fam_r2_quota_secret"],
    }))
    return config_path, secrets_path


def verify(directory, env):
    if query(f"""
        select count(*) from cron.job where jobname = '{JOB}' and active;
    """, env) != "1":
        raise RuntimeError("Expected one active staging dispatcher before the test")
    keys = provision_keys(env, WORKER)
    secret = keys["fam_r2_cleanup_secret"]
    post, active, batch, denied = (str(uuid4()) for _ in range(4))
    target = f"posts/{post}/photo"
    protected = [f"posts/{active}/photo", f"avatars/{active}", f"banners/{active}"]
    marker = f"[FAM SYNTHETIC CLEANUP {active}]"
    fixture = directory / "fixture.png"
    fixture.write_bytes(FIXTURE)
    uploaded = []
    paused = False
    config, secrets_path = deploy(directory, target, keys)
    try:
        print("Enabling only the synthetic deletion on the existing staging Worker.", flush=True)
        wrangler("deploy", "--config", str(config), "--secrets-file", str(secrets_path))
        for object_key in [target, *protected]:
            wrangler("r2", "object", "put", f"{BUCKET}/{object_key}", "--remote",
                     "--content-type", "image/png", "--file", str(fixture))
            uploaded.append(object_key)
        print("Uploaded four synthetic staging keys.", flush=True)
        # Pause the only scheduler that invokes retirement before switching the claim
        # gate. No ordinary staging post is added to this test's private batches.
        query(f"""
            begin;
            select cron.alter_job(jobid, active := false)
              from cron.job where jobname = '{JOB}' and active;
            commit;
        """, env)
        paused = True
        if query(f"select count(*) from cron.job where jobname = '{JOB}' and not active;", env) != "1":
            raise RuntimeError("The staging scheduler did not pause")
        query(f"""
            begin;
            select pg_advisory_xact_lock(73482033);
            update fam_private.r2_cleanup_settings set mode = 'live' where singleton and mode = 'dry-run';
            insert into public.posts (id,school_id,author_id,body,photo_attached)
            select '{active}'::uuid, m.school_id, m.user_id, '{marker}', true
            from public.memberships m join auth.users u on u.id=m.user_id
            where m.status='approved' and u.email ~* '@example[.](com|net|org|test)$'
            order by m.school_id,m.user_id limit 1;
            do $$
            begin
              if not exists (select 1 from public.posts where id='{active}' and body='{marker}')
                or exists (select 1 from public.posts where id='{post}')
                or (select mode from fam_private.r2_cleanup_settings where singleton) is distinct from 'live' then
                raise exception 'Synthetic fixture or staging mode did not verify';
              end if;
            end $$;
            insert into fam_private.r2_cleanup_batches(id,action,post_ids) values
              ('{batch}','delete',array['{post}'::uuid]),
              ('{denied}','delete',array['{active}'::uuid]);
            commit;
        """, env)
        status, _ = send(env, denied, active, secret)
        if status != 409:
            raise RuntimeError(f"Active fixture claim was not denied (HTTP {status})")
        status, result = send(env, batch, post, secret)
        if status != 200 or result != {"batch": batch, "action": "delete", "count": 1}:
            raise RuntimeError(f"Valid staging cleanup failed (HTTP {status})")
        if send(env, batch, post, secret)[0] != 409:
            raise RuntimeError("Staging cleanup replay was not rejected")
        print("Signed cleanup and replay checks passed.", flush=True)
        returned = directory / "returned.png"
        for object_key in protected:
            returned.unlink(missing_ok=True)
            wrangler("r2", "object", "get", f"{BUCKET}/{object_key}", "--remote", "--file", str(returned))
            if returned.read_bytes() != FIXTURE:
                raise RuntimeError("A protected fixture was modified")
        returned.unlink(missing_ok=True)
        try:
            wrangler("r2", "object", "get", f"{BUCKET}/{target}", "--remote", "--file", str(returned))
        except subprocess.CalledProcessError as error:
            detail = (error.stdout or b"") + (error.stderr or b"")
            if not any(marker in detail.lower() for marker in (b"does not exist", b"not found")):
                raise RuntimeError("Staging deletion could not be checked") from None
            # Wrangler may create the output file before the object lookup fails.
            if returned.exists() and returned.stat().st_size:
                raise RuntimeError("The removed object unexpectedly returned bytes")
        else:
            raise RuntimeError("The staging cleanup object still exists")
        uploaded.remove(target)
    finally:
        try:
            if paused:
                # If interrupted, the dispatcher remains paused until dry-run is restored.
                query(f"""
                begin;
                update fam_private.r2_cleanup_settings set mode='dry-run' where singleton;
                delete from public.posts where id='{active}' and body='{marker}';
                delete from fam_private.r2_cleanup_queue where post_id='{active}';
                delete from fam_private.r2_cleanup_batches where id in ('{batch}','{denied}');
                select cron.alter_job(jobid, active := true) from cron.job where jobname='{JOB}';
                commit;
                """, env)
            for object_key in uploaded:
                wrangler("r2", "object", "delete", f"{BUCKET}/{object_key}", "--remote")
        finally:
            wrangler("deploy", "--config", "cloudflare/wrangler.media-staging.toml",
                     "--secrets-file", str(secrets_path))


def main():
    os.umask(0o077)
    try:
        private_bucket(os.environ["CLOUDFLARE_ACCOUNT_ID"], os.environ["CLOUDFLARE_API_TOKEN"])
        with TemporaryDirectory() as work:
            directory = Path(work)
            env = database_environment(os.environ["FAM_STAGING_DATABASE_URL"], postgres_root_bundle(directory))
            verify(directory, env)
    except PostgresFailure as error:
        raise SystemExit(f"Staging cleanup check stopped: {error}") from None
    except RuntimeError as error:
        raise SystemExit(f"Staging cleanup check stopped: {error}") from None
    except Exception as error:
        raise SystemExit(f"Staging cleanup check stopped ({type(error).__name__})") from None
    print("Verified synthetic R2 deletion, replay rejection, and active post, avatar and banner preservation.")


if __name__ == "__main__":
    main()
