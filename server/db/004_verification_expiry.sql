-- Apply once, before the new backend, only to links issued with the previous 24-hour TTL.
UPDATE email_verifications
SET expires_at = expires_at - interval '23 hours 30 minutes'
WHERE used_at IS NULL AND expires_at > now();
