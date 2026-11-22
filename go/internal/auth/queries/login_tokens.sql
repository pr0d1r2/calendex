-- name: IssueLoginToken :exec
-- A new token's digest, good until expires_at (auth:V1, .:V9).
INSERT INTO login_tokens (token_sha256, expires_at, created_at, updated_at)
VALUES (@token_sha256, @expires_at, @now, @now);

-- name: RedeemLoginToken :execrows
-- Marks an issued, unused, unexpired token used; one row when it was.
-- The UPDATE locks the row: a concurrent second redeem waits, then sees
-- used_at set and matches nothing (rails auth README).
UPDATE login_tokens
SET used_at = @now::timestamp, updated_at = @now::timestamp
WHERE token_sha256 = @token_sha256 AND used_at IS NULL AND expires_at > @now;
