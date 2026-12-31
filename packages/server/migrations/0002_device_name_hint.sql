-- Initial device display name given when a device token is issued. It is applied when the
-- device first binds to the token; the device id itself always comes from the collector.
ALTER TABLE api_tokens ADD COLUMN device_name_hint TEXT;
