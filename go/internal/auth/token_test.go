package auth

import (
	"calendex/internal/testdb"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"regexp"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// noon is a fixed issue time, microsecond-exact as the column stores it.
func noon() time.Time { return time.Date(2026, 11, 25, 12, 0, 0, 0, time.UTC) }

type tokenRow struct {
	digest  string
	expires time.Time
	used    *time.Time
	created time.Time
}

// rowsOf reads the login_tokens rows issued at noon that the test's
// transaction sees; tests on the pool itself issue at the wall clock.
func rowsOf(t *testing.T, a *Auth) []tokenRow {
	t.Helper()

	rows, err := a.db.Query(t.Context(),
		"SELECT token_sha256, expires_at, used_at, created_at FROM login_tokens WHERE created_at = $1 ORDER BY id", noon())
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()

	var out []tokenRow

	for rows.Next() {
		var row tokenRow

		err := rows.Scan(&row.digest, &row.expires, &row.used, &row.created)
		if err != nil {
			t.Fatal(err)
		}

		out = append(out, row)
	}

	return out
}

func sha(token string) string {
	sum := sha256.Sum256([]byte(token))

	return hex.EncodeToString(sum[:])
}

// auth:V1, .:V9: at least 128 random bits, URL-safe.
func TestNewTokenIsURLSafeWithAtLeast128Bits(t *testing.T) {
	t.Parallel()

	token := newToken()
	if !regexp.MustCompile(`^[A-Za-z0-9_-]{43}$`).MatchString(token) {
		t.Fatalf("newToken() = %q; want 43 URL-safe characters", token)
	}

	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil || len(raw)*8 < 128 {
		t.Fatalf("newToken() decodes to %d bits, %v; want at least 128", len(raw)*8, err)
	}
}

func TestDigestIsTheHexSHA256(t *testing.T) {
	t.Parallel()

	if got := digest("abc"); got != sha("abc") || len(got) != 64 {
		t.Fatalf("digest(abc) = %q; want the 64-character hex SHA-256", got)
	}
}

func TestIssueStoresOnlyTheDigestFor15Minutes(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	token, err := issue(t.Context(), a.db, noon().In(time.FixedZone("CET", 3600)))
	if err != nil {
		t.Fatal(err)
	}

	rows := rowsOf(t, a)
	if len(rows) != 1 || rows[0].digest != sha(token) || rows[0].digest == token {
		t.Fatalf("issue() stored %+v; want one row holding only sha256(%q)", rows, token)
	}

	if !rows[0].expires.Equal(noon().Add(15*time.Minute)) || !rows[0].created.Equal(noon()) || rows[0].used != nil {
		t.Fatalf("issue() row = %+v; want created at noon UTC, expiring 15 minutes later, unused", rows[0])
	}
}

func TestIssueHandsOutADifferentTokenEachTime(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	seen := map[string]bool{}

	for range 3 {
		token, err := issue(t.Context(), a.db, noon())
		if err != nil {
			t.Fatal(err)
		}

		seen[token] = true
	}

	if len(seen) != 3 {
		t.Fatalf("issue() three times gave %d distinct tokens; want 3", len(seen))
	}
}

func TestIssueTakesOneQuery(t *testing.T) {
	t.Parallel()

	pool, counter := testdb.Pool(t)
	before := counter.Count()

	_, err := issue(t.Context(), pool, time.Now())
	if err != nil || counter.Count()-before != 1 {
		t.Fatalf("issue() = %v in %d queries; budget is 1", err, counter.Count()-before)
	}
}

func TestIssueReportsADatabaseError(t *testing.T) {
	t.Parallel()

	_, err := issue(t.Context(), brokenPool(t), noon())
	if err == nil {
		t.Fatal("issue() on an unreachable database = nil; want its error")
	}
}

// brokenPool is a pool on no database: every query fails.
func brokenPool(t *testing.T) *pgxpool.Pool {
	t.Helper()

	pool, err := pgxpool.New(t.Context(), "postgres://postgres@127.0.0.1:1/none?connect_timeout=1")
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(pool.Close)

	return pool
}

func issued(t *testing.T, a *Auth) string {
	t.Helper()

	token, err := issue(t.Context(), a.db, noon())
	if err != nil {
		t.Fatal(err)
	}

	return token
}

func redeemed(t *testing.T, a *Auth, token string, at time.Time) bool {
	t.Helper()

	ok, err := redeem(t.Context(), a.db, token, at)
	if err != nil {
		t.Fatal(err)
	}

	return ok
}

func TestRedeemIsTrueForAFreshTokenAndMarksItUsed(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	token := issued(t, a)
	at := noon().Add(time.Minute)

	if !redeemed(t, a, token, at) {
		t.Fatal("redeem(fresh token) = false; want true")
	}

	if rows := rowsOf(t, a); rows[0].used == nil || !rows[0].used.Equal(at) {
		t.Fatalf("redeem() left used_at = %v; want %v", rows[0].used, at)
	}
}

func TestRedeemIsSingleUse(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	token := issued(t, a)
	redeemed(t, a, token, noon())

	if redeemed(t, a, token, noon()) {
		t.Fatal("redeem() a second time = true; want false (auth:V1)")
	}
}

func TestRedeemIsFalseAtExactly15Minutes(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	if redeemed(t, a, issued(t, a), noon().Add(15*time.Minute)) {
		t.Fatal("redeem() 15 minutes after issue = true; want false")
	}
}

func TestRedeemIsTrueJustInside15Minutes(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())

	if !redeemed(t, a, issued(t, a), noon().Add(15*time.Minute-time.Second)) {
		t.Fatal("redeem() 1 s before 15 minutes = false; want true")
	}
}

func TestRedeemIsFalseForATokenNeverIssued(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	issued(t, a)

	if redeemed(t, a, "not-a-token", noon()) {
		t.Fatal("redeem(unknown) = true; want false")
	}
}

func TestRedeemIsFalseForTheStoredDigestItself(t *testing.T) {
	t.Parallel()

	a, _ := newAuth(t, noon())
	issued(t, a)

	if redeemed(t, a, rowsOf(t, a)[0].digest, noon()) {
		t.Fatal("redeem(stored digest) = true; want false")
	}
}

func TestRedeemTakesOneQuery(t *testing.T) {
	t.Parallel()

	pool, counter := testdb.Pool(t)
	before := counter.Count()

	_, err := redeem(t.Context(), pool, "never-issued", noon())
	if err != nil || counter.Count()-before != 1 {
		t.Fatalf("redeem() = %v in %d queries; budget is 1", err, counter.Count()-before)
	}
}

func TestRedeemReportsADatabaseError(t *testing.T) {
	t.Parallel()

	_, err := redeem(t.Context(), brokenPool(t), "x", noon())
	if err == nil {
		t.Fatal("redeem() on an unreachable database = nil; want its error")
	}
}

// Two redeems at once on separate connections: the row lock lets one win.
func TestConcurrentRedeemsLetOneWin(t *testing.T) {
	t.Parallel()

	pool, _ := testdb.Pool(t)
	now := time.Now()

	token, err := issue(t.Context(), pool, now)
	if err != nil {
		t.Fatal(err)
	}

	const racers = 8

	var (
		wins    sync.WaitGroup
		mu      sync.Mutex
		winners int
	)

	for range racers {
		wins.Go(func() {
			ok, err := redeem(context.Background(), pool, token, now)
			if err != nil {
				t.Error(err)
			}

			if ok {
				mu.Lock()
				winners++
				mu.Unlock()
			}
		})
	}

	wins.Wait()

	if winners != 1 {
		t.Fatalf("%d concurrent redeems won %d times; want exactly 1", racers, winners)
	}
}
