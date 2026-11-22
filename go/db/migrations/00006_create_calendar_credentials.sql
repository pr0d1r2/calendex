-- +goose Up
-- The owner's Google credentials of the calendar node (calendar §I,
-- .:V10): one row while connected, none after disconnect. Names, types and
-- comments as the Rails table (root V12, rails calendar README); the
-- refresh_token comment is the Rails one word for word, though the Go
-- ciphertext is AES-256-GCM (go calendar README).
CREATE TABLE calendar_credentials (
  id bigserial PRIMARY KEY,
  refresh_token text NOT NULL,
  access_token text NOT NULL,
  expires_at timestamp(6) without time zone NOT NULL,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL
);

COMMENT ON TABLE calendar_credentials IS 'Owner Google OAuth tokens, one row while connected (.:V10)';
COMMENT ON COLUMN calendar_credentials.refresh_token IS 'Active Record Encryption ciphertext of the refresh token (.:V10)';
COMMENT ON COLUMN calendar_credentials.access_token IS 'Bearer token for the calendar API';
COMMENT ON COLUMN calendar_credentials.expires_at IS 'When Google said the access token expires';

-- +goose Down
DROP TABLE calendar_credentials;
