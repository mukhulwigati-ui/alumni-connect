"""Regression tests for invalid quota observations; no live provider calls."""
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import patch
import collect_quota as quota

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

if __name__ == "__main__":
    unittest.main()
