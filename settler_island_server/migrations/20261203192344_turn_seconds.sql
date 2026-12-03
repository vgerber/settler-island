-- Seconds each human turn may take, 0 for no limit; games from before had no limit.
ALTER TABLE games ADD COLUMN turn_seconds INTEGER NOT NULL DEFAULT 0;
