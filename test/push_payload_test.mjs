import assert from 'node:assert/strict';
import test from 'node:test';
import { pushMessage } from '../cloudflare/push.mjs';

test('FCM payload uses a user-visible private Android notification on the FAM channel', () => {
  const message = pushMessage('synthetic-device');
  assert.equal(message.token, 'synthetic-device');
  assert.equal(message.android.priority, 'HIGH');
  assert.equal(message.android.notification.channel_id, 'fam_activity');
  assert.equal(message.android.notification.visibility, 'PRIVATE');
  assert.equal(message.notification.body, 'Ada notifikasi baru untuk Anda.');
  assert.ok(!Object.hasOwn(message, 'data'));
});
