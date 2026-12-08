-- one row per report; the text itself is kept too (Discord has a copy as an attachment)
CREATE TABLE reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  created INTEGER NOT NULL,          -- unix seconds
  ip_hash TEXT NOT NULL,             -- sha-256 of the IP and the day, for the rate limit only (no IP kept)
  version TEXT NOT NULL DEFAULT '',  -- the mod's version (X-Solo-Version)
  lang TEXT NOT NULL DEFAULT '',     -- the game language (X-Solo-Lang)
  map TEXT NOT NULL DEFAULT '',
  size INTEGER NOT NULL,
  body TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'new'
);
CREATE INDEX reports_ip_time ON reports (ip_hash, created);
CREATE INDEX reports_time ON reports (created);
