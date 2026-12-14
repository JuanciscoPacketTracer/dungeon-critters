-- Add the public party metadata shown on the leaderboard.
--
-- The server stores only the fields needed to render the small animated icon:
-- species id, form, female flag, shiny flag and egg flag. It does not store
-- levels, stats, moves, held items or nicknames.
--
-- This migration is additive; existing rows receive an empty party and keep
-- rendering without icons until their next accepted upload.

ALTER TABLE leaderboard_entries
  ADD COLUMN IF NOT EXISTS party jsonb NOT NULL DEFAULT '[]'::jsonb;
