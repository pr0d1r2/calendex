# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Auth
  # Base of every `/admin/*` controller (auth §I, auth:V2, .:V11): without
  # the owner's session a request gets 303 /login before any action runs.
  # CSRF protection is ApplicationController's default (Rails 8
  # protect_from_forgery with: :exception), refused with 403 (.:V11, B1).
  class AdminController < ::ApplicationController
    before_action :require_owner

    private

    def require_owner
      redirect_to('/login', status: :see_other) unless ::Auth.owner?(session)
    end
  end
end
