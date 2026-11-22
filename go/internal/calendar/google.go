package calendar

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
)

// reply is a status and its JSON body ({} when the body is empty).
type reply struct {
	status int
	body   []byte
}

// ok is the body of a 2xx reply; ErrGoogle for any other status.
func (r reply) ok() ([]byte, error) {
	if r.status < http.StatusOK || r.status >= http.StatusMultipleChoices {
		return nil, fmt.Errorf("%w: Google answered %d", ErrGoogle, r.status)
	}

	return r.body, nil
}

// perform sends one request to Google, API or OAuth (root C5: real HTTP
// to the fake server), within Timeout (calendar:V3, .:V5). Unreachable,
// too slow and a body that is not JSON are ErrGoogle; any status is a
// reply, for the caller to judge.
func (c *Calendar) perform(req *http.Request) (reply, error) {
	//nolint:gosec // G704: the URL is a GOOGLE_*_BASE of the boot config, never request input.
	resp, err := c.http.Do(req)
	if err != nil {
		return reply{}, fmt.Errorf("%w: Google unreachable: %w", ErrGoogle, err)
	}

	defer func() { _ = resp.Body.Close() }()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return reply{}, fmt.Errorf("%w: Google unreachable: %w", ErrGoogle, err)
	}

	if len(bytes.TrimSpace(body)) == 0 {
		body = []byte("{}")
	}

	if !json.Valid(body) {
		return reply{}, fmt.Errorf("%w: Google answered no JSON", ErrGoogle)
	}

	return reply{status: resp.StatusCode, body: body}, nil
}

// jsonRequest is a request carrying body as JSON, or no body when body
// is nil, with the owner's access token as its bearer.
func jsonRequest(ctx context.Context, method, target string, body []byte, token string) (*http.Request, error) {
	var reader io.Reader
	if body != nil {
		reader = bytes.NewReader(body)
	}

	//nolint:gosec // G704: target is GOOGLE_API_BASE of the boot config, never request input.
	req, err := http.NewRequestWithContext(ctx, method, target, reader)
	if err != nil {
		return nil, fmt.Errorf("%w: bad request URL: %w", ErrGoogle, err)
	}

	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)

	return req, nil
}

// formRequest is a form POST, as OAuth token and revoke take it.
func formRequest(ctx context.Context, target string, fields url.Values) (*http.Request, error) {
	//nolint:gosec // G704: target is GOOGLE_OAUTH_BASE of the boot config, never request input.
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, strings.NewReader(fields.Encode()))
	if err != nil {
		return nil, fmt.Errorf("%w: bad request URL: %w", ErrGoogle, err)
	}

	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	return req, nil
}

// decode reads a 2xx body into v; a body of another shape is ErrGoogle.
func decode(body []byte, v any) error {
	err := json.Unmarshal(body, v)
	if err != nil {
		return fmt.Errorf("%w: Google answered an unexpected shape: %w", ErrGoogle, err)
	}

	return nil
}
