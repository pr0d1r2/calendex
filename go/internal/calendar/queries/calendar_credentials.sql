-- name: CredentialExists :one
-- Whether the owner connected a Google calendar (calendar §I).
SELECT EXISTS (SELECT 1 FROM calendar_credentials) AS connected;

-- name: CurrentCredential :one
-- The connected credential: at most one row (rails calendar README).
SELECT id, refresh_token, access_token
FROM calendar_credentials
ORDER BY id
LIMIT 1;

-- name: StoreCredential :exec
-- Replaces any credential with a code exchange's tokens, in one statement:
-- connecting again replaces the row (rails calendar README).
WITH gone AS (
DELETE FROM calendar_credentials
)
INSERT INTO calendar_credentials (refresh_token, access_token, expires_at, created_at, updated_at)
VALUES (@refresh_token, @access_token, @expires_at, @now, @now);

-- name: RenewCredential :exec
-- Takes a refresh response: a new access token, and the refresh token
-- only when Google sent one (calendar:V2).
UPDATE calendar_credentials
SET access_token = @access_token,
expires_at = @expires_at,
refresh_token = COALESCE(sqlc.narg(refresh_token), refresh_token),
updated_at = @now
WHERE id = @id;

-- name: DeleteCredentials :exec
-- Forgets the tokens: the calendar is disconnected.
DELETE FROM calendar_credentials;
