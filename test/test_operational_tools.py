from datetime import datetime, timedelta, timezone
import io
import unittest

from PIL import Image

from tool.collect_quota import classify_r2, storage_total
from tool.prepare_legacy_webp import convert


class QuotaCollectorTest(unittest.TestCase):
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
