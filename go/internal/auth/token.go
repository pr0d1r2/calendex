package auth

import (
	"calendex/internal/auth/queries"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"time"
)

// TokenTTL is how long a magic link is good for (.:V9).
const TokenTTL = 15 * time.Minute

// tokenBytes is the token's randomness: 256 bits, as Rails'
// SecureRandom.urlsafe_base64(32), over the 128 .:V9 asks.
const tokenBytes = 32

// newToken is a URL-safe, unpadded base64 token of tokenBytes random bytes.
func newToken() string {
	raw := make([]byte, tokenBytes)
	_, _ = rand.Read(raw) // crypto/rand.Read never fails (Go 1.24+).

	return base64.RawURLEncoding.EncodeToString(raw)
}

// digest is the hex SHA-256 stored for a token.
func digest(token string) string {
	sum := sha256.Sum256([]byte(token))

	return hex.EncodeToString(sum[:])
}

// issue stores a new token's digest, good for TokenTTL from now, and
// returns the token: the caller mails it, the database keeps its digest.
func issue(ctx context.Context, db queries.DBTX, now time.Time) (string, error) {
	token := newToken()
	now = now.UTC()

	err := queries.New(db).IssueLoginToken(ctx, queries.IssueLoginTokenParams{
		TokenSha256: digest(token),
		ExpiresAt:   now.Add(TokenTTL),
		Now:         now,
	})
	if err != nil {
		return "", fmt.Errorf("auth: issue token: %w", err)
	}

	return token, nil
}

// redeem is true once for an issued token while expires_at > now, and
// marks it used; one UPDATE, so two concurrent redeems cannot both win.
func redeem(ctx context.Context, db queries.DBTX, token string, now time.Time) (bool, error) {
	rows, err := queries.New(db).RedeemLoginToken(ctx, queries.RedeemLoginTokenParams{
		Now:         now.UTC(),
		TokenSha256: digest(token),
	})
	if err != nil {
		return false, fmt.Errorf("auth: redeem token: %w", err)
	}

	return rows == 1, nil
}
