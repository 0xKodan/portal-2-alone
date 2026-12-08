-- one row per report. The text is kept gzip-compressed (a map's log shrinks about 8-10x); Discord has a plain copy
-- as an attachment. When the database nears its size limit the daily cron clears the oldest bodies (body = NULL),
-- keeping the row (map, note, version) for searching.
CREATE TABLE reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  created INTEGER NOT NULL,          -- unix seconds
  ip_hash TEXT NOT NULL,             -- sha-256 of the IP and the day, for the rate limit only (no IP kept)
  version TEXT NOT NULL DEFAULT '',  -- the mod's version (X-Solo-Version)
  lang TEXT NOT NULL DEFAULT '',     -- the game language (X-Solo-Lang)
  map TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',     -- the player's note, plain, for searching
  size INTEGER NOT NULL,             -- bytes received
  stored INTEGER NOT NULL,           -- bytes of the compressed body (0 once cleared)
  body BLOB,                         -- gzip of the report text; NULL once cleared
  status TEXT NOT NULL DEFAULT 'new'
);
CREATE INDEX reports_ip_time ON reports (ip_hash, created);
CREATE INDEX reports_time ON reports (created);
CREATE INDEX reports_map ON reports (map);
