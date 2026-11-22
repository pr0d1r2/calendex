-- +goose Up
-- Magic-link tokens of the auth node (auth §I, .:V9): only the SHA-256 of
-- the token is stored; a token is good once, until it expires. Names,
-- types and comments as the Rails table (root V12, rails auth README).
CREATE TABLE login_tokens (
  id bigserial PRIMARY KEY,
  token_sha256 varchar(64) NOT NULL,
  expires_at timestamp(6) without time zone NOT NULL,
  used_at timestamp(6) without time zone,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL
);

CREATE UNIQUE INDEX index_login_tokens_on_token_sha256 ON login_tokens (token_sha256);

COMMENT ON TABLE login_tokens IS 'Owner magic-link tokens, SHA-256 only (.:V9)';
COMMENT ON COLUMN login_tokens.token_sha256 IS 'Hex SHA-256 of the mailed token';
COMMENT ON COLUMN login_tokens.expires_at IS 'Issued at + 15 minutes';
COMMENT ON COLUMN login_tokens.used_at IS 'Set when redeemed; a used token never signs in again';

-- +goose Down
DROP TABLE login_tokens;
