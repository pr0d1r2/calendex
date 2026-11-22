package calendar

import (
	"errors"
	"testing"
	"time"
)

// storedRow is the credential row as the database holds it.
type storedRow struct {
	rows                      int
	refreshToken, accessToken string
	expiresAt, updatedAt      time.Time
}

func readRow(t *testing.T, c *Calendar) storedRow {
	t.Helper()

	var row storedRow

	err := c.db.QueryRow(t.Context(), `SELECT count(*) OVER (), refresh_token, access_token, expires_at, updated_at
		FROM calendar_credentials`).Scan(&row.rows, &row.refreshToken, &row.accessToken, &row.expiresAt, &row.updatedAt)
	if err != nil {
		t.Fatal(err)
	}

	return row
}

func TestCurrentIsNilWithoutACredential(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))

	cred, err := c.current(t.Context())
	if cred != nil || err != nil {
		t.Fatalf("current() = %+v, %v; want nil, nil", cred, err)
	}
}

func TestCurrentReportsADatabaseError(t *testing.T) {
	t.Parallel()

	_, err := New(testConfig("http://g"), failingDB{}).current(t.Context())
	if !errors.Is(err, errBoom) {
		t.Fatalf("current() error = %v; want the database's", err)
	}
}

// .:V10: only the ciphertext of the refresh token is in the table.
func TestStoreKeepsTheRefreshTokenEncrypted(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	noon := time.Date(2026, 1, 5, 12, 0, 0, 0, time.UTC)
	c.now = func() time.Time { return noon }
	connect(t, c)

	row := readRow(t, c)
	if row.refreshToken == storedRefresh || row.accessToken != goodToken ||
		!row.expiresAt.Equal(noon.Add(3599*time.Second)) || !row.updatedAt.Equal(noon) {
		t.Fatalf("stored row = %+v; want the refresh token sealed, the access token, expiry and time", row)
	}

	cred, err := c.current(t.Context())
	if err != nil || cred.refreshToken != storedRefresh || cred.accessToken != goodToken {
		t.Fatalf("current() = %+v, %v; want the tokens back", cred, err)
	}
}

func TestStoringAgainReplacesTheCredential(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	connect(t, c)

	err := c.store(t.Context(), token{AccessToken: freshToken, ExpiresIn: 60, RefreshToken: fakeRefresh})
	if err != nil {
		t.Fatal(err)
	}

	if row := readRow(t, c); row.rows != 1 || row.accessToken != freshToken {
		t.Fatalf("after a second store: %+v; want one row, the new tokens", row)
	}
}

func TestStoreRefusesATokenResponseWithoutBothTokens(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))

	for _, tok := range []token{{AccessToken: "a", ExpiresIn: 1}, {RefreshToken: "r", ExpiresIn: 1}} {
		err := c.store(t.Context(), tok)
		if !errors.Is(err, errIncompleteToken) || !errors.Is(err, ErrGoogle) {
			t.Errorf("store(%+v) error = %v; want errIncompleteToken", tok, err)
		}
	}

	if connected, _ := c.Connected(t.Context()); connected {
		t.Fatal("an incomplete token response was stored")
	}
}

func TestStoreReportsADatabaseError(t *testing.T) {
	t.Parallel()

	err := New(testConfig("http://g"), failingDB{}).store(t.Context(), token{AccessToken: "a", RefreshToken: "r"})
	if !errors.Is(err, errBoom) {
		t.Fatalf("store() error = %v; want the database's", err)
	}
}

func TestRenewKeepsTheRefreshTokenUnlessGoogleSendsOne(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	connect(t, c)
	cred, _ := c.current(t.Context())

	err := c.renew(t.Context(), cred, token{AccessToken: freshToken, ExpiresIn: 3599})
	if err != nil {
		t.Fatal(err)
	}

	kept, _ := c.current(t.Context())
	if kept.refreshToken != storedRefresh || kept.accessToken != freshToken || cred.accessToken != freshToken {
		t.Fatalf("after renew without a refresh token: %+v (in hand %+v); want it kept, the new access token",
			kept, cred)
	}
}

func TestRenewTakesANewRefreshToken(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	connect(t, c)
	cred, _ := c.current(t.Context())

	err := c.renew(t.Context(), cred, token{AccessToken: freshToken, ExpiresIn: 3599, RefreshToken: fakeRefresh})
	if err != nil {
		t.Fatal(err)
	}

	renewed, _ := c.current(t.Context())
	if renewed.refreshToken != fakeRefresh || cred.refreshToken != fakeRefresh {
		t.Fatalf("after renew with a refresh token: %+v; want the new one", renewed)
	}
}

func TestRenewRefusesAResponseWithoutAnAccessToken(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	connect(t, c)
	cred, _ := c.current(t.Context())

	err := c.renew(t.Context(), cred, token{RefreshToken: "r"})
	if !errors.Is(err, errIncompleteToken) {
		t.Fatalf("renew() error = %v; want errIncompleteToken", err)
	}
}

func TestRenewReportsADatabaseError(t *testing.T) {
	t.Parallel()

	err := New(testConfig("http://g"), failingDB{}).renew(t.Context(), &credential{}, token{AccessToken: "a"})
	if !errors.Is(err, errBoom) {
		t.Fatalf("renew() error = %v; want the database's", err)
	}
}

func TestForgetDeletesTheCredential(t *testing.T) {
	t.Parallel()

	c, _ := newCalendar(t, newGoogle(t))
	connect(t, c)

	err := c.forget(t.Context())
	if connected, _ := c.Connected(t.Context()); err != nil || connected {
		t.Fatalf("forget() = %v, still connected %v; want gone", err, connected)
	}
}

func TestForgetReportsADatabaseError(t *testing.T) {
	t.Parallel()

	err := New(testConfig("http://g"), failingDB{}).forget(t.Context())
	if !errors.Is(err, errBoom) {
		t.Fatalf("forget() error = %v; want the database's", err)
	}
}

func TestExpiresAtIsNowPlusExpiresIn(t *testing.T) {
	t.Parallel()

	now := time.Date(2026, 1, 5, 12, 0, 0, 0, time.UTC)
	if got := expiresAt(now, token{ExpiresIn: 60}); !got.Equal(now.Add(time.Minute)) {
		t.Fatalf("expiresAt() = %v; want a minute later", got)
	}
}
