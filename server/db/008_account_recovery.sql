CREATE TABLE account_recoveries (
  token_digest char(64) PRIMARY KEY,
  user_id uuid REFERENCES users(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL
);

CREATE INDEX account_recoveries_expiry_idx ON account_recoveries (expires_at);

CREATE TABLE recovery_request_limits (
  account_key char(64) PRIMARY KEY,
  attempts integer NOT NULL CHECK (attempts > 0),
  blocked_until timestamptz NOT NULL,
  last_request_at timestamptz NOT NULL
);
