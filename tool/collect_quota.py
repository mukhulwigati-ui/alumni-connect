"""Publish measurements from supported provider APIs to the FAM quota dashboard."""

from datetime import datetime, timedelta, timezone
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


http = build_opener(NoRedirect())
UTC = timezone.utc
CLASS_A = set("""
    ListBuckets PutBucket ListObjects ListObjectsV2 PutObject CopyObject CompleteMultipartUpload
    CreateMultipartUpload LifecycleStorageTierTransition ListMultipartUploads UploadPart
    UploadPartCopy ListParts PutBucketEncryption PutBucketCors PutBucketLifecycleConfiguration
""".lower().split())
CLASS_B = set("""
    HeadBucket HeadObject GetObject UsageSummary GetBucketEncryption GetBucketLocation
    GetBucketCors GetBucketLifecycleConfiguration
""".lower().split())
FREE = set("deleteobject deleteobjects deletebucket abortmultipartupload".split())

CLOUDFLARE_QUERY = """
query FAMQuota($account: string!, $day: Time!, $month: Time!, $recent: Time!, $now: Time!) {
  viewer {
    accounts(filter: {accountTag: $account}) {
      workersInvocationsAdaptive(limit: 1, filter: {datetime_geq: $day, datetime_leq: $now}) {
        sum { requests }
      }
      r2OperationsAdaptiveGroups(limit: 500, filter: {datetime_geq: $month, datetime_leq: $now}) {
        sum { requests }
        dimensions { actionType }
      }
      r2StorageAdaptiveGroups(limit: 1000, orderBy: [datetime_DESC],
        filter: {datetime_geq: $recent, datetime_leq: $now}) {
        max { payloadSize metadataSize }
        dimensions { bucketName datetime }
      }
    }
  }
}
"""


def stamp(value):
    return value.isoformat(timespec="seconds").replace("+00:00", "Z")


def request(url, *, token=None, body=None, headers=None):
    headers = {"Accept": "application/json", **(headers or {})}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    # Retry transient provider failures only. Never retry signed ingest POSTs:
    # an ambiguous response could otherwise repeat a successful write.
    retryable = not url.endswith("/rest/v1/rpc/fam_ingest_quota")
    for attempt in range(3 if retryable else 1):
        try:
            with http.open(Request(url, data=data, headers=headers), timeout=20) as response:
                raw = response.read(4_000_001)
                if len(raw) > 4_000_000:
                    raise ValueError("Provider response exceeded the response limit")
                return json.loads(raw) if raw else None
        except HTTPError as error:
            if not retryable or attempt == 2 or error.code not in (408, 429, 500, 502, 503, 504):
                raise
            error.close()
        except (URLError, TimeoutError):
            if not retryable or attempt == 2:
                raise
        print("Transient observation request failure; retrying.", flush=True)
        time.sleep(2 ** (attempt + 1))


def count(value):
    if type(value) is not int or value < 0:
        raise ValueError("Invalid count")
    return value


def classify_r2(records):
    if len(records) >= 500:
        raise ValueError("Incomplete operation totals")
    a = b = 0
    for record in records:
        action = re.sub(r"[^a-z]", "", record["dimensions"]["actionType"].lower())
        amount = count(record["sum"]["requests"])
        if action in FREE:
            continue
        # Include unknown operations in both estimates until their billing class is documented.
        if action not in CLASS_B:
            a += amount
        if action not in CLASS_A:
            b += amount
    return a, b


def storage_total(records, now):
    if not records or len(records) >= 1000:
        raise ValueError("Missing or incomplete storage samples")
    buckets = {}
    for record in records:
        info = record["dimensions"]
        observed = datetime.fromisoformat(info["datetime"].replace("Z", "+00:00"))
        maximum = record["max"]
        size = count(maximum["payloadSize"]) + count(maximum["metadataSize"])
        previous = buckets.get(info["bucketName"])
        if previous is None or observed > previous[0]:
            buckets[info["bucketName"]] = observed, size
    oldest = min(observed for observed, _ in buckets.values())
    if any(observed > now for observed, _ in buckets.values()):
        raise ValueError("Future storage samples")
    if now - oldest > timedelta(hours=2):
        raise ValueError("Stale storage samples")
    return sum(size for _, size in buckets.values())


def cloudflare(now, month, reset):
    day = now.replace(hour=0, minute=0, second=0)
    data = request("https://api.cloudflare.com/client/v4/graphql", token=os.environ["FAM_CF_ANALYTICS_TOKEN"],
        body={"query": CLOUDFLARE_QUERY, "variables": {
            "account": os.environ["FAM_CF_ACCOUNT"], "day": stamp(day), "month": stamp(month),
            "now": stamp(now), "recent": stamp(now - timedelta(hours=2)),
        }})
    if data.get("errors"):
        raise ValueError("Cloudflare analytics query failed")
    (account,) = data["data"]["viewer"]["accounts"]
    # A missing daily Workers sample after UTC midnight is not a measured
    # zero, and must not prevent independently valid R2 observations.
    incomplete = []
    try:
        counters = account["workersInvocationsAdaptive"]
        if not isinstance(counters, list) or len(counters) != 1:
            raise ValueError("Workers request total unavailable")
        workers = count(counters[0]["sum"]["requests"])
    except (KeyError, TypeError, ValueError, IndexError, AttributeError):
        incomplete.append("Workers request total unavailable")
    else:
        yield "worker_requests", workers, day + timedelta(days=1), "provider"
    try:
        records = account["r2OperationsAdaptiveGroups"]
        if not isinstance(records, list):
            raise ValueError("R2 operation totals unavailable")
        a, b = classify_r2(records)
    except (KeyError, TypeError, ValueError, IndexError, AttributeError):
        incomplete.append("R2 operation totals unavailable")
    else:
        yield "r2_class_a", a, reset, "estimate"
        yield "r2_class_b", b, reset, "estimate"
    try:
        records = account["r2StorageAdaptiveGroups"]
        if not isinstance(records, list):
            raise ValueError("R2 storage unavailable")
        stored_bytes = storage_total(records, now)
    except (KeyError, TypeError, ValueError, IndexError, AttributeError):
        incomplete.append("R2 storage unavailable")
    else:
        yield "r2_storage_bytes", stored_bytes, None, "provider"
    # Keep callers (especially the deployment readiness check) fail-closed
    # while preserving confirmed measurements already published by the job.
    if incomplete:
        raise ValueError("; ".join(incomplete))


def github(now, month, reset):
    repository = os.environ["GITHUB_REPOSITORY"]
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("Invalid repository")
    token = os.environ["GITHUB_TOKEN"]
    base = f"https://api.github.com/repos/{repository}/actions"
    cache = request(f"{base}/cache/usage", token=token)
    yield "github_actions_cache_bytes", count(cache["active_caches_size_in_bytes"]), None, "provider"

    artifacts = 0
    for page in range(1, 31):
        result = request(f"{base}/artifacts?per_page=100&page={page}", token=token)
        records = result["artifacts"]
        artifacts += sum(count(record["size_in_bytes"]) for record in records if not record["expired"])
        if len(records) < 100:
            yield "github_actions_artifact_bytes", artifacts, None, "estimate"
            break
    else:
        raise ValueError("Artifact listing is incomplete")

    billing_token = os.getenv("FAM_GITHUB_BILLING_TOKEN")
    if billing_token:
        owner = repository.split("/")[0]
        query = urlencode({"year": month.year, "month": month.month})
        billing = request(f"https://api.github.com/users/{owner}/settings/billing/usage?{query}",
            token=billing_token)
        items = billing["usageItems"]
        # Public standard runners may be absent from the billing report. Only sum measured SKUs.
        minutes = [item["quantity"] for item in items
            if item["product"].lower() == "actions" and item["unitType"].lower() == "minutes"]
        if minutes:
            if any(type(value) not in (int, float) or value < 0 for value in minutes):
                raise ValueError("Invalid minutes")
            from math import ceil, isfinite
            if any(not isfinite(value) for value in minutes):
                raise ValueError("Non-finite minutes")
            yield "github_actions_minutes", ceil(sum(minutes)), reset, "provider"


def publish(sample, now):
    metric, used, reset_at, source = sample
    payload = json.dumps({"metric": metric, "used": used, "observed_at": stamp(now),
        "reset_at": stamp(reset_at) if reset_at else None, "source": source}, separators=(",", ":"))
    signature = hmac.new(os.environ["FAM_QUOTA_INGEST_SECRET"].encode(),
        f"fam-quota-v1\n{payload}".encode(), hashlib.sha256).hexdigest()
    endpoint = urlsplit(os.environ["FAM_QUOTA_SUPABASE_URL"])
    if not re.fullmatch(r"[a-z0-9]+\.supabase\.co", endpoint.netloc) or endpoint.scheme != "https":
        raise ValueError("Invalid destination")
    request(f"https://{endpoint.netloc}/rest/v1/rpc/fam_ingest_quota",
        body={"payload": payload, "signature": signature},
        headers={"apikey": os.environ["FAM_QUOTA_PUBLISHABLE_KEY"]})
    print(f"Published {metric}")


def production_defaults():
    # Use the same public client configuration as the deployed Flutter app.
    app = (Path(__file__).resolve().parents[1] / "lib" / "main.dart").read_text()
    for name in ("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY"):
        output = f"FAM_QUOTA_{name}" if name == "SUPABASE_URL" else "FAM_QUOTA_PUBLISHABLE_KEY"
        if not os.getenv(output):
            match = re.search(rf"fromEnvironment\('{name}',\s*defaultValue: '([^']+)'", app)
            if not match:
                raise ValueError("Production public client configuration is missing")
            os.environ[output] = match.group(1)


def main():
    if len(os.getenv("FAM_QUOTA_INGEST_SECRET", "")) < 32:
        print("Quota publication is unconfigured.")
        return 1
    production_defaults()
    now = datetime.now(UTC).replace(microsecond=0)
    month = now.replace(day=1, hour=0, minute=0, second=0)
    reset = (month + timedelta(days=32)).replace(day=1)
    failed = False
    for collector in (cloudflare, github):
        try:
            for sample in collector(now, month, reset):
                try:
                    publish(sample, now)
                except Exception as error:
                    # A failed signed write is not retried; continue with the
                    # remaining independent measurements instead.
                    print(f"{sample[0]} publication failed ({type(error).__name__}).")
                    failed = True
        except Exception as error:
            # Never include request URLs, response bodies, tokens, or exception messages in CI logs.
            print(f"{collector.__name__} observations incomplete ({type(error).__name__}).")
            failed = True
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
