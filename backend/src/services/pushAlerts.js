import { cert, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';
import { env } from '../config/env.js';
import { getDatabase } from '../db/connection.js';

const channelId = 'sentinel_critical_alerts_v1';
let messaging;

export function getPushMessaging() {
  const credentials = process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
  if (!credentials) return null;
  messaging ??= getMessaging(initializeApp({
    credential: cert(JSON.parse(credentials)),
  }, 'sentinel-push'));
  return messaging;
}

export function registerPushToken(token, userId, session) {
  const db = getDatabase();
  db.prepare('DELETE FROM push_registrations WHERE expires_at <= ?').run(new Date().toISOString());
  db.prepare(`
    INSERT INTO push_registrations (token, user_id, session_jti, expires_at)
    VALUES (?, ?, ?, ?)
    ON CONFLICT(token) DO UPDATE SET
      user_id = excluded.user_id, session_jti = excluded.session_jti,
      expires_at = excluded.expires_at
  `).run(token, userId, session.jti, new Date(session.exp).toISOString());
}

export async function sendCriticalPush(alert, firebase = getPushMessaging()) {
  if (!firebase || alert?.status !== 'active' || alert.severity !== 'critical') return;
  const db = getDatabase();
  const recipients = db.prepare(`
    SELECT p.token, p.session_jti
    FROM push_registrations p JOIN users u ON u.id = p.user_id
    WHERE p.expires_at > ? AND u.is_active = 1 AND u.role IN ('admin', 'nurse')
      AND NOT EXISTS (SELECT 1 FROM revoked_tokens r WHERE r.jti = p.session_jti)
      AND (? = 0 OR u.role = 'admin' OR (u.ward IS NOT NULL AND u.ward = ?))
  `).all(new Date().toISOString(), Number(env.enforceWardScope), alert.ward ?? null);

  for (let start = 0; start < recipients.length; start += 500) {
    const batch = recipients.slice(start, start + 500);
    const response = await firebase.sendEachForMulticast({
      tokens: batch.map(({ token }) => token),
      // Keep patient details and readings inside the authenticated app.
      notification: {
        title: 'SENTINEL-Ward critical alert',
        body: 'Open the app to review the active alert.',
      },
      android: {
        priority: 'high',
        ttl: 60_000,
        notification: {
          channelId,
          priority: 'high',
          sound: 'sentinel_critical_alarm',
          visibility: 'private',
          tag: `critical-alert-${alert.id}`,
        },
      },
    });
    for (const [i, result] of response.responses.entries()) {
      if (result.error?.code === 'messaging/registration-token-not-registered') {
        const { token, session_jti: session } = batch[i];
        db.prepare('DELETE FROM push_registrations WHERE token = ? AND session_jti = ?').run(token, session);
      }
    }
    if (response.failureCount) {
      console.warn('[push] Critical notifications rejected:', response.failureCount);
    }
  }
}
