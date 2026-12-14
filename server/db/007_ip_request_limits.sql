CREATE TABLE ip_request_limits (
  ip_key char(64) PRIMARY KEY,
  request_count integer NOT NULL CHECK (request_count >= 0),
  violations integer NOT NULL CHECK (violations >= 0),
  window_started_at timestamptz NOT NULL,
  blocked_until timestamptz NOT NULL,
  last_request_at timestamptz NOT NULL
);
