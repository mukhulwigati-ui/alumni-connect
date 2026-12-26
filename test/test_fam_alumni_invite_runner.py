import json
import sys
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tool"))
import fam_alumni_invite_runner as runner

BATCH = "00000000-0000-0000-0000-000000000001"
PREP = json.dumps({"count": 1, "invite_token": "a"*64, "gateway_jwt": "abc.def.ghi"})


class TestInvitationRunner(unittest.TestCase):
    def test_success(self):
        sql = Mock(side_effect=["t", BATCH, PREP, "t"])
        send = Mock(return_value={"sent": 1, "failed": 0, "held": 0})
        self.assertEqual(runner.dispatch({}, sql, send), 1)
        send.assert_called_once_with(BATCH, "a"*64, "abc.def.ghi")
        self.assertIn("complete_alumni_invite_batch", sql.call_args.args[0])

    def test_no_claim_no_network(self):
        sql = Mock(side_effect=["t", ""])
        send = Mock()
        self.assertEqual(runner.dispatch({}, sql, send), 0)
        send.assert_not_called()

    def test_preparation_failure_disables(self):
        sql = Mock(side_effect=["t", BATCH, "null", ""])
        send = Mock()
        with self.assertRaises(runner.StopDispatch):
            runner.dispatch({}, sql, send)
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)
        send.assert_not_called()

    def test_partial_failure_disables_no_retry(self):
        sql = Mock(side_effect=["t", BATCH, PREP, ""])
        send = Mock(return_value={"sent": 0, "failed": 1, "held": 0})
        with self.assertRaises(runner.StopDispatch):
            runner.dispatch({}, sql, send)
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)
        send.assert_called_once()

    def test_timeout_disables_no_retry(self):
        sql = Mock(side_effect=["t", BATCH, PREP, ""])
        send = Mock(side_effect=TimeoutError("do not expose error"))
        with self.assertRaisesRegex(runner.StopDispatch, "^$"):
            runner.dispatch({}, sql, send)
        send.assert_called_once()
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)

    def test_preflight_denies_dispatch(self):
        sql = Mock(side_effect=["f", ""])
        send = Mock()
        with self.assertRaises(runner.StopDispatch):
            runner.dispatch({}, sql, send)
        send.assert_not_called()
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)

    def test_ledger_mismatch_disables(self):
        sql = Mock(side_effect=["t", BATCH, PREP, "f", ""])
        send = Mock(return_value={"sent": 1, "failed": 0, "held": 0})
        with self.assertRaises(runner.StopDispatch):
            runner.dispatch({}, sql, send)
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)

    def test_allowed_event_main_only(self):
        for event, action in (("workflow_dispatch", "preflight"), ("workflow_dispatch", "dispatch"), ("schedule", "dispatch")):
            self.assertTrue(runner.allowed_event("refs/heads/main", event, action))
            self.assertFalse(runner.allowed_event("refs/heads/other", event, action))
        self.assertFalse(runner.allowed_event("refs/heads/main", "schedule", "preflight"))
        self.assertFalse(runner.allowed_event("refs/heads/main", "pull_request", "dispatch"))

    def test_scheduled_no_bulk_no_network(self):
        sql = Mock(side_effect=["t", ""])
        send = Mock()
        self.assertEqual(runner.dispatch({}, sql, send, scheduled=True), 0)
        self.assertEqual(sql.call_args.args[0], runner.BULK_CLAIM)
        self.assertIn("mode='bulk'", runner.BULK_CLAIM)
        self.assertIn("for update", runner.BULK_CLAIM)
        send.assert_not_called()

    def test_scheduled_mode_change_before_send_disables(self):
        sql = Mock(side_effect=["t", BATCH, "null", ""])
        send = Mock()
        with self.assertRaises(runner.StopDispatch):
            runner.dispatch({}, sql, send, scheduled=True)
        self.assertIn("mode='bulk'", sql.call_args_list[2].args[0])
        self.assertIn("for update", sql.call_args_list[2].args[0])
        self.assertEqual(sql.call_args.args[0], runner.DISABLE)
        send.assert_not_called()

    def test_scheduled_bulk_success(self):
        sql = Mock(side_effect=["t", BATCH, PREP, "t"])
        send = Mock(return_value={"sent": 1, "failed": 0, "held": 0})
        self.assertEqual(runner.dispatch({}, sql, send, scheduled=True), 1)
        self.assertEqual(sql.call_args_list[1].args[0], runner.BULK_CLAIM)
        send.assert_called_once()

    def test_redirect_is_rejected(self):
        self.assertIsNone(runner.NoRedirect().redirect_request(None, None, 302, "", None, "https://example.invalid"))

    def test_transport_invalid_token_no_network(self):
        with patch.object(runner, "build_opener") as opener:
            with self.assertRaises(runner.StopDispatch):
                runner.invoke(BATCH, "bad", "abc.def.ghi")
            opener.assert_not_called()


if __name__ == "__main__":
    unittest.main()
