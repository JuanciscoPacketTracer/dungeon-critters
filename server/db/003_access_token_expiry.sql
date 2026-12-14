ALTER TABLE sessions
  ADD COLUMN access_expires_at timestamptz NOT NULL DEFAULT (now() + interval '15 minutes');

UPDATE sessions
SET access_expires_at = LEAST(expires_at, access_expires_at);
