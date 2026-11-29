package calendar

import (
	"calendex/internal/calendar/queries"
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

// errIncompleteToken is a token response without the tokens a credential
// needs: nothing is stored (rails calendar README).
var errIncompleteToken = fmt.Errorf("%w: token response without access or refresh token", ErrGoogle)

// credential is the owner's Google tokens (calendar §I, .:V10), the
// refresh token opened: at most one row, there while connected.
type credential struct {
	id           int64
	refreshToken string
	accessToken  string
}

// current is the connected credential; nil and no error when there is
// none.
func (c *Calendar) current(ctx context.Context) (*credential, error) {
	row, err := queries.New(c.db).CurrentCredential(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil //nolint:nilnil // not connected is not an error (rails calendar README).
	}

	if err != nil {
		return nil, fmt.Errorf("calendar: read the credential: %w", err)
	}

	// A token that no longer opens (the secret key changed) is a calendar
	// failure like any other, not a 500: the slot page shows its notice, a
	// booking POST answers 503, the notice job mails without a Meet link
	// (.:V5, .:V6). Reconnecting stores a token under the current key.
	refreshToken, err := c.sealer.open(row.RefreshToken)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrGoogle, err)
	}

	return &credential{id: row.ID, refreshToken: refreshToken, accessToken: row.AccessToken}, nil
}

// store replaces any credential with the tokens of a code exchange; a
// response lacking either token stores nothing (errIncompleteToken).
func (c *Calendar) store(ctx context.Context, tok token) error {
	if tok.AccessToken == "" || tok.RefreshToken == "" {
		return errIncompleteToken
	}

	now := c.now().UTC()

	err := queries.New(c.db).StoreCredential(ctx, queries.StoreCredentialParams{
		RefreshToken: c.sealer.seal(tok.RefreshToken),
		AccessToken:  tok.AccessToken,
		ExpiresAt:    expiresAt(now, tok),
		Now:          now,
	})
	if err != nil {
		return fmt.Errorf("calendar: store the credential: %w", err)
	}

	return nil
}

// renew takes a refresh response: a new access token, and the refresh
// token when Google sends one (real Google usually does not).
func (c *Calendar) renew(ctx context.Context, cred *credential, tok token) error {
	if tok.AccessToken == "" {
		return errIncompleteToken
	}

	refreshToken := pgtype.Text{}
	if tok.RefreshToken != "" {
		refreshToken = pgtype.Text{String: c.sealer.seal(tok.RefreshToken), Valid: true}
	}

	now := c.now().UTC()

	err := queries.New(c.db).RenewCredential(ctx, queries.RenewCredentialParams{
		ID: cred.id, AccessToken: tok.AccessToken, ExpiresAt: expiresAt(now, tok), RefreshToken: refreshToken, Now: now,
	})
	if err != nil {
		return fmt.Errorf("calendar: renew the credential: %w", err)
	}

	cred.accessToken = tok.AccessToken
	if tok.RefreshToken != "" {
		cred.refreshToken = tok.RefreshToken
	}

	return nil
}

// forget deletes the credential: the calendar is disconnected.
func (c *Calendar) forget(ctx context.Context) error {
	err := queries.New(c.db).DeleteCredentials(ctx)
	if err != nil {
		return fmt.Errorf("calendar: delete the credential: %w", err)
	}

	return nil
}

// expiresAt is when Google said the access token expires; stored, never
// consulted: the refresh is reactive (rails calendar README).
func expiresAt(now time.Time, tok token) time.Time {
	return now.Add(time.Duration(tok.ExpiresIn) * time.Second)
}
