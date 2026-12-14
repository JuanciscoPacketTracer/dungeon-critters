CREATE TABLE public_alias_reservations (
  alias_normalized text PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reserved_until timestamptz NOT NULL,
  CONSTRAINT public_alias_reservations_format CHECK (alias_normalized ~ '^[a-z0-9_-]{3,20}$')
);

CREATE INDEX public_alias_reservations_expiry_idx ON public_alias_reservations (reserved_until);
