CREATE TABLE password_attempts (
  account_key char(64) PRIMARY KEY,
  failures integer NOT NULL CHECK (failures > 0),
  blocked_until timestamptz NOT NULL,
  last_attempt_at timestamptz NOT NULL
);
