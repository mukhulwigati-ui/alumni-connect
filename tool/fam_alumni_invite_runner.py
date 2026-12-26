#!/usr/bin/env python3
"""Trusted main-only runner: no credential, query-result or recipient logging."""
import argparse
import json
import os
import re
import ssl
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.error import HTTPError
from urllib.request import HTTPSHandler, HTTPRedirectHandler, ProxyHandler, Request, build_opener

from verify_cloudflare_staging import database_environment, postgres_root_bundle, query

PROJECT = "wkcqdolvkggokbpiyelc"
ENDPOINT = f"https://{PROJECT}.supabase.co/functions/v1/fam-alumni-invite-dispatch"
UUID = re.compile(r"[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}")
TOKEN = re.compile(r"[a-f0-9]{64}")
JWT = re.compile(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+")
DISABLE = "update fam_private.alumni_invite_control set mode='disabled',updated_at=now() where singleton=true;"
CLAIM = "select coalesce(fam_invite_runner_private.claim_alumni_invite_batch()::text,'');"
# Lock the controller in the SAME short transaction as the mode check and
# claim. The psql \gset consumes the lock-query output; only the UUID is
# returned. Never hold a controller or ledger lock over HTTPS.
BULK_LOCK = r"""begin;
select singleton as invite_control_present from fam_private.alumni_invite_control
where singleton=true for update \gset
"""
BULK_MODE = "exists(select 1 from fam_private.alumni_invite_control where singleton=true and mode='bulk')"
BULK_CLAIM = BULK_LOCK + f"""select coalesce(case when {BULK_MODE}
 then fam_invite_runner_private.claim_alumni_invite_batch() end::text,'');
commit;"""


def prepare_sql(batch_id, scheduled):
    if not UUID.fullmatch(batch_id):
        raise StopDispatch()
    call = f"fam_invite_runner_private.prepare_alumni_invite_batch('{batch_id}'::uuid)"
    if scheduled:
        return BULK_LOCK + f"select coalesce(case when {BULK_MODE} then {call} end::text,'null');\ncommit;"
    return f"select coalesce({call}::text,'null');"


def allowed_event(ref, event, action):
    return ref == "refs/heads/main" and (
        (event == "workflow_dispatch" and action in ("preflight", "dispatch"))
        or (event == "schedule" and action == "dispatch")
    )


class StopDispatch(RuntimeError):
    """Never include response data or credentials in this error."""


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def invoke(batch_id, invite_token, gateway_jwt):
    if not UUID.fullmatch(batch_id) or not TOKEN.fullmatch(invite_token) or not JWT.fullmatch(gateway_jwt):
        raise StopDispatch()
    # No proxy, redirects, retry or response logging. TLS and hostname verification
    # use the runner's trusted OS certificate bundle.
    opener = build_opener(ProxyHandler({}), NoRedirect(), HTTPSHandler(context=ssl.create_default_context()))
    req = Request(
        ENDPOINT, method="POST", data=json.dumps({"batch_id": batch_id}).encode("utf-8"),
        headers={"Content-Type": "application/json", "X-Fam-Invite-Token": invite_token,
                 "Authorization": "Bearer " + gateway_jwt},
    )
    try:
        with opener.open(req, timeout=45) as res:
            if res.status != 200:
                raise StopDispatch()
            raw = res.read(4097)
    except HTTPError:
        raise StopDispatch() from None
    if len(raw) > 4096:
        raise StopDispatch()
    data = json.loads(raw)
    if not isinstance(data, dict) or set(data) != {"sent", "failed", "held"}:
        raise StopDispatch()
    if any(type(data[k]) is not int or not 0 <= data[k] <= 4 for k in data):
        raise StopDispatch()
    return data


def preflight(env, sql=query):
    # Verify owner-only functions and existence of both scoped secrets by name.
    check = """begin read only;
select (
 current_user='postgres'
 and (select count(*)=4 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where ((n.nspname='fam_private' and p.proname='dispatch_alumni_invites'
           and trim(p.prosrc)='select 0;')
       or (n.nspname='fam_invite_runner_private' and p.proname in
           ('claim_alumni_invite_batch','prepare_alumni_invite_batch','complete_alumni_invite_batch')
           and p.prosrc !~* '(net[.]http_|extensions[.]http)'))
   and pg_get_userbyid(p.proowner)='postgres' and not p.prosecdef
   and not has_function_privilege('anon',p.oid,'EXECUTE')
   and not has_function_privilege('authenticated',p.oid,'EXECUTE')
   and not has_function_privilege('service_role',p.oid,'EXECUTE'))
 and exists(select 1 from pg_namespace where nspname='fam_invite_runner_private'
   and pg_get_userbyid(nspowner)='postgres')
 and not exists(select 1 from (values ('anon'),('authenticated'),('service_role')) as api(role_name)
   where has_schema_privilege(api.role_name,'fam_invite_runner_private','USAGE')
      or has_schema_privilege(api.role_name,'fam_invite_runner_private','CREATE')
      or has_schema_privilege(api.role_name,'fam_invite_runner_private','USAGE WITH GRANT OPTION')
      or has_schema_privilege(api.role_name,'fam_invite_runner_private','CREATE WITH GRANT OPTION'))
 and not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname<>'fam_invite_runner_private' and p.prosrc ilike '%fam_invite_runner_private.%'
     and (has_function_privilege('anon',p.oid,'EXECUTE')
       or has_function_privilege('authenticated',p.oid,'EXECUTE')
       or has_function_privilege('service_role',p.oid,'EXECUTE')))
 and current_setting('log_statement') in ('none','ddl')
 and (select count(*)=2 from vault.secrets where name in
   ('fam_alumni_invite_job_token','fam_alumni_invite_gateway_jwt'))
 and not exists(select 1 from cron.job where command ilike '%dispatch_alumni_invites%')
 and current_setting('log_parameter_max_length_on_error')='0'
 and coalesce(current_setting('pgaudit.log_parameter',true),'off')='off'
 and coalesce(current_setting('auto_explain.log_nested_statements',true),'off')='off'
);
rollback;"""
    if sql(check, env) != "t":
        raise StopDispatch()


def dispatch(env, sql=query, send=invoke, *, scheduled=False):
    """One new batch only; no old queue is replayed. Returns aggregate count."""
    try:
        preflight(env, sql)
        batch_id = sql(BULK_CLAIM if scheduled else CLAIM, env)
        if not batch_id:
            return 0
        if not UUID.fullmatch(batch_id):
            raise StopDispatch()
        # UUID is strictly validated before interpolation; values never logged.
        prepared = json.loads(sql(prepare_sql(batch_id, scheduled), env))
        if not isinstance(prepared, dict) or set(prepared) != {"count", "invite_token", "gateway_jwt"}:
            raise StopDispatch()
        expected = prepared["count"]
        if type(expected) is not int or not 1 <= expected <= 4:
            raise StopDispatch()
        token, jwt = prepared["invite_token"], prepared["gateway_jwt"]
        if not isinstance(token, str) or not isinstance(jwt, str) or not TOKEN.fullmatch(token) or not JWT.fullmatch(jwt):
            raise StopDispatch()
        result = send(batch_id, token, jwt)
        if result != {"sent": expected, "failed": 0, "held": 0}:
            raise StopDispatch()
        if sql(f"select fam_invite_runner_private.complete_alumni_invite_batch('{batch_id}'::uuid,{expected});", env) != "t":
            raise StopDispatch()
        return expected
    except BaseException:
        # No retries, no exception details; if DB is unavailable, stale/in-flight
        # guards prevent further batches on recovery. Preserve the ledger.
        try:
            sql(DISABLE, env)
        except BaseException:
            pass
        raise StopDispatch() from None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("preflight", "dispatch"))
    args = parser.parse_args()
    try:
        event = os.environ.get("GITHUB_EVENT_NAME")
        if not allowed_event(os.environ.get("GITHUB_REF"), event, args.action):
            raise StopDispatch()
        with TemporaryDirectory() as tmp:
            env = database_environment(os.environ["FAM_PRODUCTION_DATABASE_URL"], postgres_root_bundle(Path(tmp)), project=PROJECT)
            if args.action == "preflight":
                preflight(env)
                print("Read-only invitation runner preflight passed. No dispatch.")
            else:
                count = dispatch(env, scheduled=event == "schedule")
                print(f"Invitation batch completed: {count} accepted by Auth. Check provider delivery separately.")
    except BaseException:
        print("Invitation runner stopped. Check controller and aggregate ledger; do not blindly retry.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
