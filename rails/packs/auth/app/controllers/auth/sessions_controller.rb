# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Auth
  # Owner sign-in by magic link (root §I `/login`, auth:V1, .:V9). The
  # session is Rails' encrypted cookie; it holds only the sign-in time,
  # which expires the session 14 days on (Auth.owner?, .:V11).
  class SessionsController < ::ApplicationController
    # GET /login/:token: a fresh session for the owner, once per link.
    def show
      return refuse unless ::Auth::LoginToken.redeem(params[:token])

      reset_session
      session.merge!(::Auth.signed_in)
      redirect_to('/admin', status: :see_other)
    end

    # GET /login: the email form.
    def new; end

    # POST /login: one answer for every address; the job alone decides
    # whether a link goes out, so no response tells the owner's apart.
    def create
      ::Auth::MagicLinkJob.perform_later(params[:email].to_s)
      redirect_to(login_path, status: :see_other, notice: t('.sent'))
    end

    # POST /logout: the session ends, whoever held it (CSRF-checked, .:V11).
    def destroy
      reset_session
      redirect_to(login_path, status: :see_other)
    end

    private

    # A used, expired or unknown link: 410 and the form to ask again.
    def refuse
      flash.now[:notice] = t('auth.sessions.show.gone')
      render(:new, status: :gone)
    end
  end
end
