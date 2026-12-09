CREATE TABLE push_registrations (
    token TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    session_jti TEXT NOT NULL,
    expires_at TEXT NOT NULL
);

CREATE INDEX idx_push_session ON push_registrations(session_jti);
CREATE INDEX idx_push_expiry ON push_registrations(expires_at);
