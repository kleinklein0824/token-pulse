-- TokenPulse 0005_budget.sql — budget guard config + sanitized alert delivery history
CREATE TABLE IF NOT EXISTS budget_config (
  id           INTEGER PRIMARY KEY CHECK (id = 1),
  config_json  TEXT NOT NULL,
  updated_at   TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS budget_alert_log (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  webhook_id  TEXT NOT NULL,
  alert_key   TEXT NOT NULL,
  level       TEXT NOT NULL,
  sent_at     TEXT NOT NULL,
  ok          INTEGER NOT NULL DEFAULT 0 CHECK (ok IN (0,1)),
  detail      TEXT
);
CREATE INDEX IF NOT EXISTS idx_budget_alert_lookup ON budget_alert_log (webhook_id, alert_key, sent_at);
