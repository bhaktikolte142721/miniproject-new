import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

test('critical pushes respect ward, expiry and logout and omit patient data', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-push-'));
  process.env.DATABASE_PATH = path.join(directory, 'push.db');
  process.env.ENFORCE_WARD_SCOPE = 'true';
  const { getDatabase, closeDatabase } = await import('../src/db/connection.js');
  const { runMigrations } = await import('../src/db/migrate.js');
  const { registerPushToken, sendCriticalPush } = await import('../src/services/pushAlerts.js');
  try {
    const db = getDatabase();
    runMigrations(db);
    const createUser = db.prepare(`
      INSERT INTO users (username, full_name, password_hash, role, ward, is_active)
      VALUES (?, 'Test Staff', 'fixture', ?, ?, ?)
    `);
    const future = new Date(Date.now() + 60_000).toISOString();
    for (const [name, ward, active, exp] of [
      ['eligible', 'Ward A', 1, future],
      ['other-ward', 'Ward B', 1, future],
      ['disabled', 'Ward A', 0, future],
      ['revoked', 'Ward A', 1, future],
      ['expired', 'Ward A', 1, '2000-01-01T00:00:00.000Z'],
    ]) {
      const id = createUser.run(name, 'nurse', ward, active).lastInsertRowid;
      registerPushToken(name, id, { jti: name, exp });
      if (name === 'revoked') {
        db.prepare('INSERT INTO revoked_tokens (jti, user_id, expires_at) VALUES (?, ?, ?)').run(name, id, exp);
      }
    }
    const messages = [];
    const firebase = {
      async sendEachForMulticast(message) {
        messages.push(message);
        return { failureCount: 0, responses: [{ success: true }] };
      },
    };
    const alert = { id: 5, ward: 'Ward A', status: 'active', severity: 'critical', message: 'Private test detail' };
    await sendCriticalPush({ ...alert, severity: 'warning' }, firebase);
    await sendCriticalPush(alert, firebase);
    assert.equal(messages.length, 1);
    assert.deepEqual(messages[0].tokens, ['eligible']);
    assert.equal(messages[0].android.notification.channelId, 'sentinel_critical_alerts_v1');
    assert.equal(messages[0].android.notification.sound, 'sentinel_critical_alarm');
    assert.doesNotMatch(JSON.stringify(messages[0]), /Private test detail|Ward A/);
  } finally {
    closeDatabase();
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
