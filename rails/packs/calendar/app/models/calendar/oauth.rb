# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # Google OAuth for the owner (root §I connect & callback, .:V10): the
  # authorize URL, the code exchange, the refresh grant and revoke, at
  # GOOGLE_OAUTH_BASE with GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET.
  module Oauth
    SCOPE = 'https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.freebusy'
    public_constant :SCOPE

    # The fixed authorize parameters: a code, offline access, and consent
    # every time, so Google always sends a refresh token.
    AUTHORIZE = { response_type: 'code', scope: ::Calendar::Oauth::SCOPE, access_type: 'offline', prompt: 'consent' }
                .freeze
    public_constant :AUTHORIZE

    module_function

    # Where the owner consents. `state` comes back on the callback; a
    # `login_hint` is passed on (the fake Google's `expired` hint yields
    # an expired access token, for trying the refresh).
    def authorize_url(state, login_hint = nil)
      query = { client_id: settings.client_id, redirect_uri: settings.redirect_uri, state:, login_hint: }
      "#{settings.oauth_base}/o/oauth2/v2/auth?#{::Calendar::Oauth::AUTHORIZE.merge(query).compact.to_query}"
    end

    # The token response for the callback's code.
    def exchange(code) = token(grant_type: 'authorization_code', code:, redirect_uri: settings.redirect_uri)

    # A token response with a fresh access token (calendar:V2).
    def refresh(refresh_token) = token(grant_type: 'refresh_token', refresh_token:)

    # Revokes a token at Google.
    def revoke(token) = post('/revoke', token:)

    # A token grant with the client's id and secret.
    def token(fields) = post('/token', client_id: settings.client_id, client_secret: settings.client_secret, **fields)

    # A form POST to the OAuth base; the 2xx body, else Calendar::Error.
    def post(path, fields)
      ::Calendar::Http.perform(::Calendar::Http.form("#{settings.oauth_base}#{path}", fields)).json!
    end

    # The pack's GOOGLE_* settings (config/calendar.yml).
    def settings = ::Rails.configuration.x.calendar
  end
end
