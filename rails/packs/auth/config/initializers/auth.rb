# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Auth settings from root §I env (PORT), read at boot through the pack's
# auth.yml, so no code reads ENV at run time.
::Rails.application.configure do
  config.x.auth = config_for(::Rails.root.join('packs/auth/config/auth.yml'))
  # /login/:token holds the magic-link token: logged as [FILTERED] (.:V9).
  config.filter_redirect << %r{\A(?:https?://[^/]+)?/login/}
end

# A bad CSRF token answers 403 in every build (.:V11, B1), not Rails'
# default 422.
::ActionDispatch::ExceptionWrapper.rescue_responses['ActionController::InvalidAuthenticityToken'] = :forbidden
