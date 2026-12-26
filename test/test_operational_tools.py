from datetime import datetime, timedelta, timezone
import io
import unittest
from unittest.mock import patch
from tool import collect_quota as quota

from PIL import Image

from tool.collect_quota import classify_r2, storage_total
from tool.prepare_legacy_webp import convert


class QuotaCollectorTest(unittest.TestCase):
    def test_transient_provider_failure_recovers(self):
        from urllib.error import HTTPError
        from unittest.mock import MagicMock
        with patch.object(quota.http, "open", side_effect=[
            HTTPError("https://example.invalid", 503, "unavailable", {}, None),
            MagicMock(__enter__=MagicMock(return_value=io.BytesIO(b'{"ok": true}')),
                 __exit__=MagicMock(return_value=False)),
        ]) as opened, patch.object(quota.time, "sleep") as pause:
            self.assertEqual(quota.request("https://example.invalid"), {"ok": True})
            self.assertEqual(opened.call_count, 2)
            pause.assert_called_once_with(2)

    def test_ingest_is_not_replayed_after_failure(self):
        from urllib.error import URLError
        with patch.object(quota.http, "open", side_effect=URLError("offline")) as opened, patch.object(quota.time, "sleep") as pause:
            with self.assertRaises(URLError):
                quota.request("https://example.invalid/rest/v1/rpc/fam_ingest_quota", body={})
            self.assertEqual(opened.call_count, 1)
            pause.assert_not_called()

    def test_r2_classes_count_unknown_conservatively(self):
        def operation(name, requests):
            return {"dimensions": {"actionType": name}, "sum": {"requests": requests}}

        self.assertEqual(classify_r2([
            operation("PutObject", 2), operation("HeadObject", 3),
            operation("DeleteObject", 12), operation("NewAction", 4),
        ]), (6, 7))

    def test_r2_storage_takes_latest_for_each_bucket_and_rejects_missing_data(self):
        now = datetime.now(timezone.utc)

        def storage(name, age, size):
            return {
                "dimensions": {"bucketName": name, "datetime": (now - timedelta(minutes=age)).isoformat()},
                "max": {"payloadSize": size, "metadataSize": 1},
            }

        self.assertEqual(storage_total([storage("media", 2, 10), storage("media", 9, 30),
            storage("second", 4, 5)], now), 17)
        with self.assertRaises(ValueError):
            storage_total([], now)
        with self.assertRaises(ValueError):
            storage_total([storage("media", 121, 10)], now)


class LegacyWebpTest(unittest.TestCase):
    def test_verified_output_obeys_bounds_without_upscaling(self):
        original = io.BytesIO()
        Image.new("RGB", (2000, 600), "green").save(original, format="PNG", compress_level=0)
        for kind, expected in (("avatar", (512, 154)), ("banner", (1500, 450)),
                              ("post", (1440, 432)), ("umkm", (1440, 432))):
            candidate, dimensions = convert(original.getvalue(), kind)
            self.assertEqual(dimensions, expected)
            self.assertLess(len(candidate), len(original.getvalue()))
            with Image.open(io.BytesIO(candidate)) as downloaded:
                self.assertEqual(downloaded.format, "WEBP")
                self.assertEqual(downloaded.size, expected)
            self.assertIsNone(convert(candidate, kind))


class QuotaValidationTests(unittest.TestCase):
    def test_future_storage_rejected(self):
        now = datetime(2026, 1, 1, tzinfo=timezone.utc)
        record = {"dimensions": {"bucketName": "test", "datetime": quota.stamp(now + timedelta(minutes=1))}, "max": {"payloadSize": 1, "metadataSize": 2}}
        with self.assertRaisesRegex(ValueError, "Future storage"):
            quota.storage_total([record], now)

    def test_empty_worker_totals_rejected(self):
        now = datetime(2026, 1, 1, tzinfo=timezone.utc)
        data = {"data": {"viewer": {"accounts": [{"workersInvocationsAdaptive": []}]}}}
        with patch.dict("os.environ", {"FAM_CF_ANALYTICS_TOKEN": "test", "FAM_CF_ACCOUNT": "test"}), patch.object(quota, "request", return_value=data):
            with self.assertRaisesRegex(ValueError, "Workers request total unavailable"):
                list(quota.cloudflare(now, now, now + timedelta(days=31)))

    def test_explicit_zero_is_valid(self):
        now = datetime(2026, 1, 1, tzinfo=timezone.utc)
        data = {"data": {"viewer": {"accounts": [{"workersInvocationsAdaptive": [{"sum": {"requests": 0}}]}]}}}
        with patch.dict("os.environ", {"FAM_CF_ANALYTICS_TOKEN": "test", "FAM_CF_ACCOUNT": "test"}), patch.object(quota, "request", return_value=data):
            self.assertEqual(next(quota.cloudflare(now, now, now + timedelta(days=31)))[1], 0)

    def test_missing_workers_does_not_discard_valid_r2_samples(self):
        now = datetime(2026, 1, 1, 0, 10, tzinfo=timezone.utc)
        reset = datetime(2026, 2, 1, tzinfo=timezone.utc)
        account = {
            "workersInvocationsAdaptive": [],
            "r2OperationsAdaptiveGroups": [
                {"dimensions": {"actionType": "GetObject"}, "sum": {"requests": 7}},
            ],
            "r2StorageAdaptiveGroups": [
                {"dimensions": {"bucketName": "media", "datetime": quota.stamp(now)},
                 "max": {"payloadSize": 1234, "metadataSize": 2}},
            ],
        }
        data = {"data": {"viewer": {"accounts": [account]}}}
        with patch.dict("os.environ", {"FAM_CF_ANALYTICS_TOKEN": "test", "FAM_CF_ACCOUNT": "test"}), patch.object(quota, "request", return_value=data):
            samples = quota.cloudflare(now, now.replace(day=1, hour=0, minute=0), reset)
            self.assertEqual(next(samples), ("r2_class_a", 0, reset, "estimate"))
            self.assertEqual(next(samples), ("r2_class_b", 7, reset, "estimate"))
            self.assertEqual(next(samples), ("r2_storage_bytes", 1236, None, "provider"))
            with self.assertRaisesRegex(ValueError, "Workers request total unavailable"):
                next(samples)

    def test_malformed_r2_totals_do_not_discard_storage_or_workers(self):
        now = datetime(2026, 1, 1, tzinfo=timezone.utc)
        reset = now + timedelta(days=31)
        account = {
            "workersInvocationsAdaptive": [{"sum": {"requests": 25}}],
            "r2OperationsAdaptiveGroups": None,
            "r2StorageAdaptiveGroups": [
                {"dimensions": {"bucketName": "media", "datetime": quota.stamp(now)},
                 "max": {"payloadSize": 5, "metadataSize": 1}},
            ],
        }
        with patch.dict("os.environ", {"FAM_CF_ANALYTICS_TOKEN": "test", "FAM_CF_ACCOUNT": "test"}), patch.object(quota, "request", return_value={"data": {"viewer": {"accounts": [account]}}}):
            samples = quota.cloudflare(now, now, reset)
            self.assertEqual(next(samples), ("worker_requests", 25, now + timedelta(days=1), "provider"))
            self.assertEqual(next(samples), ("r2_storage_bytes", 6, None, "provider"))
            with self.assertRaisesRegex(ValueError, "R2 operation totals unavailable"):
                next(samples)

    def test_failed_publication_does_not_stop_other_samples(self):
        def cloudflare(now, month, reset):
            yield ("worker_requests", 1, reset, "provider")
            yield ("r2_class_b", 7, reset, "estimate")
        def github(now, month, reset):
            yield ("github_actions_cache_bytes", 9, None, "provider")
        attempted = []
        def publish(sample, now):
            attempted.append(sample[0])
            if sample[0] == "worker_requests":
                raise TimeoutError("unavailable")
        with patch.dict("os.environ", {"FAM_QUOTA_INGEST_SECRET": "x" * 32}), patch.object(quota, "production_defaults"), patch.object(quota, "cloudflare", cloudflare), patch.object(quota, "github", github), patch.object(quota, "publish", publish):
            self.assertEqual(quota.main(), 1)
        self.assertEqual(attempted, ["worker_requests", "r2_class_b", "github_actions_cache_bytes"])

    def test_nonfinite_minutes_rejected(self):
        now = datetime(2026, 1, 1, tzinfo=timezone.utc)
        responses = [{"active_caches_size_in_bytes": 0}, {"artifacts": []}, {"usageItems": [{"product": "actions", "unitType": "minutes", "quantity": float("nan")}]}]
        with patch.dict("os.environ", {"GITHUB_REPOSITORY": "example/test", "GITHUB_TOKEN": "test", "FAM_GITHUB_BILLING_TOKEN": "test"}), patch.object(quota, "request", side_effect=responses):
            with self.assertRaisesRegex(ValueError, "Non-finite minutes"):
                list(quota.github(now, now, now + timedelta(days=31)))



class WorkerReleaseSmokeTest(unittest.TestCase):
    def test_matches_sitemap_directive_after_managed_robots_prefix(self):
        from unittest.mock import Mock
        from tool.deploy_smart_sharing import check_endpoint

        response = io.BytesIO(b"# Managed robots policy\n" * 90 + b"Sitemap: https://example.org/sitemap.xml\n")
        response.status = 200
        opener = Mock()
        opener.open.return_value = response
        self.assertTrue(check_endpoint(opener, "https://example.org/robots.txt", 200, b"Sitemap:"))
        self.assertTrue(opener.open.call_args.args[0].startswith("https://example.org/robots.txt?check="))


class AndroidAppLinkTest(unittest.TestCase):
    def test_auth_routes_are_exact_and_official_only(self):
        import os
        import tempfile
        import xml.etree.ElementTree as xml
        from pathlib import Path
        from tool.configure_android import configure, ANDROID
        with tempfile.TemporaryDirectory() as tmp:
            old = os.getcwd()
            os.chdir(tmp)
            try:
                root = Path("android/app/src/main")
                (root / "res/values").mkdir(parents=True)
                (root / "kotlin/id/alumniconnect/alumni_connect").mkdir(parents=True)
                (root / "AndroidManifest.xml").write_text(
                    '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                    '<application><activity android:name=".MainActivity" />'
                    '</application></manifest>')
                Path("assets/images").mkdir(parents=True)
                Path("assets/images/fam_logo.png").write_bytes(bytes.fromhex("89504e470d0a1a0a"))
                configure()
                configure()
                activity = xml.parse(root / "AndroidManifest.xml").find("application/activity")
                filters = activity.findall("intent-filter")
                exact = [data.attrib for f in filters for data in f.findall("data")
                         if data.get(ANDROID + "path") is not None]
                self.assertEqual(len(exact), 4)
                self.assertEqual({d[ANDROID + "path"] for d in exact},
                    {"/aktivasi/", "/aktivasi", "/buka-aplikasi/", "/buka-aplikasi"})
                self.assertTrue(all(d[ANDROID + "host"] == "famedia.web.id" and
                    d[ANDROID + "scheme"] == "https" for d in exact))
                self.assertTrue(all(f.get(ANDROID + "autoVerify") == "true"
                    for f in filters))
            finally:
                os.chdir(old)
