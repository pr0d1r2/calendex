package calendar

import (
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// badURL holds a control character, which net/url refuses.
const badURL = "http://\x7f"

// serving is a calendar whose Google is handler.
func serving(t *testing.T, handler http.HandlerFunc) (*Calendar, string) {
	t.Helper()

	server := httptest.NewServer(handler)
	t.Cleanup(server.Close)

	return New(testConfig(server.URL), nil), server.URL
}

// performPost sends an empty form POST to target through c.
func performPost(t *testing.T, c *Calendar, target string) (reply, error) {
	t.Helper()

	req, err := formRequest(t.Context(), target, url.Values{})
	if err != nil {
		t.Fatal(err)
	}

	return c.perform(req)
}

func TestPerformAnswersTheStatusAndTheBody(t *testing.T) {
	t.Parallel()

	g := newGoogle(t)

	rep, err := performPost(t, New(testConfig(g.server.URL), nil), g.server.URL+"/token")
	if err != nil || rep.status != http.StatusOK || string(rep.body) != string(fixture(t, "token")) {
		t.Fatalf("perform() = %d %q, %v; want 200 and token.json", rep.status, rep.body, err)
	}
}

func TestPerformReadsAnEmptyBodyAsAnEmptyObject(t *testing.T) {
	t.Parallel()

	c, base := serving(t, func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) })

	rep, err := performPost(t, c, base)
	if err != nil || rep.status != http.StatusNoContent || string(rep.body) != "{}" {
		t.Fatalf("perform() = %d %q, %v; want 204 {}", rep.status, rep.body, err)
	}
}

func TestPerformRefusesABodyThatIsNotJSON(t *testing.T) {
	t.Parallel()

	c, base := serving(t, func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadGateway)
		_, _ = io.WriteString(w, "<html>")
	})

	_, err := performPost(t, c, base)
	if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered no JSON") {
		t.Fatalf("perform() error = %v; want ErrGoogle, no JSON", err)
	}
}

func TestPerformTurnsARefusedConnectionIntoErrGoogle(t *testing.T) {
	t.Parallel()

	closed := httptest.NewServer(http.NotFoundHandler())
	closed.Close()

	_, err := performPost(t, New(testConfig(closed.URL), nil), closed.URL)
	if !errors.Is(err, ErrGoogle) || !strings.Contains(err.Error(), "Google unreachable") {
		t.Fatalf("perform(%s) error = %v; want ErrGoogle, unreachable", closed.URL, err)
	}
}

// calendar:V3, .:V5: a Google slower than the timeout is an error.
func TestPerformGivesUpAfterTheTimeout(t *testing.T) {
	t.Parallel()

	release := make(chan struct{})
	c, base := serving(t, func(http.ResponseWriter, *http.Request) { <-release })
	t.Cleanup(func() { close(release) })

	c.http.Timeout = 50 * time.Millisecond
	start := time.Now()

	_, err := performPost(t, c, base)
	if !errors.Is(err, ErrGoogle) || time.Since(start) > time.Second {
		t.Fatalf("perform() = %v after %v; want ErrGoogle at the timeout", err, time.Since(start))
	}
}

// calendar:V4, B1: concurrent calls reuse idle connections; the default
// transport kept 2 per host and dialled one per call past that.
func TestPerformReusesConnectionsUnderConcurrentCalls(t *testing.T) {
	t.Parallel()

	const calls, waves = 32, 4

	var dials atomic.Int64

	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		time.Sleep(20 * time.Millisecond)

		_, _ = io.WriteString(w, "{}")
	}))
	server.Config.ConnState = func(_ net.Conn, state http.ConnState) {
		if state == http.StateNew {
			dials.Add(1)
		}
	}
	server.Start()
	t.Cleanup(server.Close)

	c := New(testConfig(server.URL), nil)

	for range waves {
		var wg sync.WaitGroup
		for range calls {
			wg.Go(func() {
				_, err := performPost(t, c, server.URL)
				if err != nil {
					t.Error(err)
				}
			})
		}

		wg.Wait()
	}

	if got := dials.Load(); got > calls {
		t.Fatalf("%d waves of %d calls opened %d connections; want ≤ %d, reused", waves, calls, got, calls)
	}
}

func TestPerformTurnsABodyCutShortIntoErrGoogle(t *testing.T) {
	t.Parallel()

	c, base := serving(t, func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Length", "100")
		_, _ = io.WriteString(w, "{}")
	})

	_, err := performPost(t, c, base)
	if !errors.Is(err, ErrGoogle) || !strings.Contains(err.Error(), "Google unreachable") {
		t.Fatalf("perform() error = %v; want ErrGoogle, unreachable", err)
	}
}

func TestOkHandsOutTheBodyOfA2xxOnly(t *testing.T) {
	t.Parallel()

	for _, status := range []int{200, 204, 299} {
		body, err := (reply{status: status, body: []byte("{}")}).ok()
		if err != nil || string(body) != "{}" {
			t.Errorf("ok() for %d = %q, %v; want the body", status, body, err)
		}
	}

	for _, status := range []int{199, 300, 401, 500} {
		_, err := (reply{status: status}).ok()
		if !errors.Is(err, ErrGoogle) || !strings.HasSuffix(err.Error(), "Google answered "+strconv.Itoa(status)) {
			t.Errorf("ok() for %d error = %v; want ErrGoogle, Google answered %d", status, err, status)
		}
	}
}

func TestJSONRequestCarriesTheBodyAndTheBearer(t *testing.T) {
	t.Parallel()

	req, err := jsonRequest(t.Context(), http.MethodPost, "http://g/x", []byte(`{"a":1}`), "tok")
	if err != nil {
		t.Fatal(err)
	}

	body, _ := io.ReadAll(req.Body)
	if string(body) != `{"a":1}` || req.Header.Get("Content-Type") != "application/json" ||
		req.Header.Get("Authorization") != "Bearer tok" {
		t.Fatalf("jsonRequest() = %q %v; want the JSON body and the bearer", body, req.Header)
	}
}

func TestJSONRequestSendsNoBodyWhenThereIsNone(t *testing.T) {
	t.Parallel()

	req, err := jsonRequest(t.Context(), http.MethodDelete, "http://g/x", nil, "tok")
	if err != nil || req.Body != nil {
		t.Fatalf("jsonRequest(nil) body = %v, %v; want none", req.Body, err)
	}
}

func TestRequestsRefuseABadURLAsErrGoogle(t *testing.T) {
	t.Parallel()

	_, jsonErr := jsonRequest(t.Context(), http.MethodPost, badURL, nil, "tok")
	_, formErr := formRequest(t.Context(), badURL, url.Values{})

	if !errors.Is(jsonErr, ErrGoogle) || !errors.Is(formErr, ErrGoogle) {
		t.Fatalf("requests to a bad URL = %v, %v; want ErrGoogle", jsonErr, formErr)
	}
}

func TestFormRequestPostsTheFields(t *testing.T) {
	t.Parallel()

	fields := url.Values{fieldGrantType: {fieldRefreshToken}, fieldRefreshToken: {"r"}}

	req, err := formRequest(t.Context(), "http://g/token", fields)
	if err != nil {
		t.Fatal(err)
	}

	body, _ := io.ReadAll(req.Body)
	if req.Method != http.MethodPost || string(body) != "grant_type=refresh_token&refresh_token=r" ||
		req.Header.Get("Content-Type") != "application/x-www-form-urlencoded" {
		t.Fatalf("formRequest() = %s %q %v; want a form POST", req.Method, body, req.Header)
	}
}

func TestDecodeRefusesAnotherShapeAsErrGoogle(t *testing.T) {
	t.Parallel()

	var tok token

	err := decode([]byte(`[]`), &tok)
	if !errors.Is(err, ErrGoogle) {
		t.Fatalf("decode([]) error = %v; want ErrGoogle", err)
	}
}
