-- Repair the existing staging schema before starting the f03d8cb backend.
--
-- Why this exists:
--   The deployed backend expects the columns and tables from migrations
--   001_sessions.sql and 003..008, but the live Supabase database was created
--   from an older schema. It therefore fails at boot with:
--     ERROR: column "expires_at" does not exist
--
-- This migration is additive and idempotent. It never drops tables or rows.
-- Run it once in the Supabase SQL Editor (staging project only) inside the
-- transaction below, after taking a backup.
--
-- If Render's PGOPTIONS sets a non-public search_path (for example the
-- isolated dungeon_critters_staging schema), put this line BEFORE "BEGIN;" in
-- the same SQL Editor execution, replacing the schema name with the one from
-- Render:
--   SET search_path TO dungeon_critters_staging, public;
--
-- Migrations 003..008 remain the canonical schema files and should be committed
-- to the repository. This file is the staging repair bridge for a database that
-- already existed before those migrations.

BEGIN;

-- Base columns that may be absent in the old schema.
ALTER TABLE IF EXISTS users
  ADD COLUMN IF NOT EXISTS verified_at timestamptz;
ALTER TABLE IF EXISTS users
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

CREATE TABLE IF NOT EXISTS email_verifications (
  token_digest text PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at timestamptz,
  used_at timestamptz
);
ALTER TABLE IF EXISTS email_verifications
  ADD COLUMN IF NOT EXISTS expires_at timestamptz;
ALTER TABLE IF EXISTS email_verifications
  ADD COLUMN IF NOT EXISTS used_at timestamptz;
UPDATE email_verifications
SET expires_at = COALESCE(expires_at, now() - interval '1 second')
WHERE expires_at IS NULL;
ALTER TABLE email_verifications
  ALTER COLUMN expires_at SET NOT NULL;

ALTER TABLE IF EXISTS sessions
  ADD COLUMN IF NOT EXISTS expires_at timestamptz;
ALTER TABLE IF EXISTS sessions
  ADD COLUMN IF NOT EXISTS access_expires_at timestamptz;
ALTER TABLE IF EXISTS sessions
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz;
ALTER TABLE IF EXISTS sessions
  ADD COLUMN IF NOT EXISTS created_at timestamptz NOT NULL DEFAULT now();

-- Existing sessions predate access_expires_at. Preserve a 30 day refresh
-- lifetime from their creation date and force a fresh access token after
-- 15 minutes.
UPDATE sessions
SET expires_at = COALESCE(created_at, now()) + interval '30 days'
WHERE expires_at IS NULL;
UPDATE sessions
SET access_expires_at = LEAST(expires_at, now() + interval '15 minutes')
WHERE access_expires_at IS NULL;
ALTER TABLE sessions
  ALTER COLUMN expires_at SET NOT NULL;
ALTER TABLE sessions
  ALTER COLUMN access_expires_at SET NOT NULL;

CREATE INDEX IF NOT EXISTS sessions_user_active_idx
  ON sessions (user_id, created_at)
  WHERE revoked_at IS NULL;

-- 005_alias_reservations.sql
-- The table can already exist from a partial/older migration. Add the missing
-- columns instead of assuming CREATE TABLE will create the full shape.
CREATE TABLE IF NOT EXISTS public_alias_reservations (
  alias_normalized text PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reserved_until timestamptz NOT NULL,
  CONSTRAINT public_alias_reservations_format
    CHECK (alias_normalized ~ '^[a-z0-9_-]{3,20}$')
);
ALTER TABLE IF EXISTS public_alias_reservations
  ADD COLUMN IF NOT EXISTS alias_normalized text;
ALTER TABLE IF EXISTS public_alias_reservations
  ADD COLUMN IF NOT EXISTS user_id uuid;
ALTER TABLE IF EXISTS public_alias_reservations
  ADD COLUMN IF NOT EXISTS reserved_until timestamptz;
UPDATE public_alias_reservations
SET reserved_until = COALESCE(reserved_until, now() + interval '90 days')
WHERE reserved_until IS NULL;
CREATE INDEX IF NOT EXISTS public_alias_reservations_expiry_idx
  ON public_alias_reservations (reserved_until);

-- 006_password_attempts.sql
CREATE TABLE IF NOT EXISTS password_attempts (
  account_key char(64) PRIMARY KEY,
  failures integer NOT NULL CHECK (failures > 0),
  blocked_until timestamptz NOT NULL,
  last_attempt_at timestamptz NOT NULL
);

-- 007_ip_request_limits.sql
CREATE TABLE IF NOT EXISTS ip_request_limits (
  ip_key char(64) PRIMARY KEY,
  request_count integer NOT NULL CHECK (request_count >= 0),
  violations integer NOT NULL CHECK (violations >= 0),
  window_started_at timestamptz NOT NULL,
  blocked_until timestamptz NOT NULL,
  last_request_at timestamptz NOT NULL
);

-- 008_account_recovery.sql
CREATE TABLE IF NOT EXISTS account_recoveries (
  token_digest char(64) PRIMARY KEY,
  user_id uuid REFERENCES users(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS account_recoveries_expiry_idx
  ON account_recoveries (expires_at);

CREATE TABLE IF NOT EXISTS recovery_request_limits (
  account_key char(64) PRIMARY KEY,
  attempts integer NOT NULL CHECK (attempts > 0),
  blocked_until timestamptz NOT NULL,
  last_request_at timestamptz NOT NULL
);

COMMIT;
