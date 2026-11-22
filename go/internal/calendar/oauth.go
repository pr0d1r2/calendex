package calendar

import (
	"context"
	"net/url"
)

// Scope asks for event writes and free/busy reads (rails calendar README).
const Scope = "https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy"

// OAuth form and query field names (RFC 6749).
const (
	fieldClientID     = "client_id"
	fieldCode         = "code"
	fieldGrantType    = "grant_type"
	fieldRefreshToken = "refresh_token"
)

// token is a Google token response: a code exchange or a refresh grant.
type token struct {
	AccessToken  string `json:"access_token"`  //nolint:tagliatelle // RFC 6749 names.
	ExpiresIn    int64  `json:"expires_in"`    //nolint:tagliatelle // RFC 6749 names.
	RefreshToken string `json:"refresh_token"` //nolint:tagliatelle // RFC 6749 names.
}

// authorizeURL is where the owner consents (root §I connect): a code,
// offline access and consent every time, so Google always sends a
// refresh token. state comes back on the callback; a loginHint is passed
// on (the fake Google's "expired" yields an expired access token).
func (c *Calendar) authorizeURL(state, loginHint string) string {
	query := url.Values{
		fieldClientID:   {c.cfg.ClientID},
		"redirect_uri":  {c.cfg.RedirectURI},
		"response_type": {fieldCode},
		"scope":         {Scope},
		"access_type":   {"offline"},
		"prompt":        {"consent"},
		"state":         {state},
	}
	if loginHint != "" {
		query.Set("login_hint", loginHint)
	}

	return c.cfg.OAuthBase + "/o/oauth2/v2/auth?" + query.Encode()
}

// exchange is the token response for the callback's code.
func (c *Calendar) exchange(ctx context.Context, code string) (token, error) {
	return c.grant(ctx, url.Values{
		fieldGrantType: {"authorization_code"}, fieldCode: {code}, "redirect_uri": {c.cfg.RedirectURI},
	})
}

// refresh is a token response with a fresh access token (calendar:V2).
func (c *Calendar) refresh(ctx context.Context, refreshToken string) (token, error) {
	return c.grant(ctx, url.Values{fieldGrantType: {fieldRefreshToken}, fieldRefreshToken: {refreshToken}})
}

// revoke revokes a token at Google.
func (c *Calendar) revoke(ctx context.Context, tok string) error {
	_, err := c.oauthPost(ctx, "/revoke", url.Values{"token": {tok}})

	return err
}

// grant is a token grant with the client's id and secret.
func (c *Calendar) grant(ctx context.Context, fields url.Values) (token, error) {
	fields.Set(fieldClientID, c.cfg.ClientID)
	fields.Set("client_secret", c.cfg.ClientSecret)

	body, err := c.oauthPost(ctx, "/token", fields)
	if err != nil {
		return token{}, err
	}

	var tok token

	return tok, decode(body, &tok)
}

// oauthPost is a form POST to the OAuth base: the 2xx body, else ErrGoogle.
func (c *Calendar) oauthPost(ctx context.Context, path string, fields url.Values) ([]byte, error) {
	req, err := formRequest(ctx, c.cfg.OAuthBase+path, fields)
	if err != nil {
		return nil, err
	}

	rep, err := c.perform(req)
	if err != nil {
		return nil, err
	}

	return rep.ok()
}
