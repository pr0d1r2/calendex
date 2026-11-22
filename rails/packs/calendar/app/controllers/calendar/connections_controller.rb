# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # The owner connects and disconnects Google Calendar (root §I
  # `/admin/calendar`, calendar:T1). Every action, the OAuth callback
  # included, needs the owner session (.:V11): the state the callback
  # checks lives in that session (calendar:V1, .:V10).
  class ConnectionsController < ::Auth::AdminController
    STATE_KEY = 'calendar_oauth_state'
    public_constant :STATE_KEY

    # GET /admin/calendar: connected or not, and the button for the other.
    def show = page

    # GET /admin/calendar/connect: 302 to Google's consent with a fresh
    # random state bound to this session. A `login_hint` is passed on.
    def new
      state = ::SecureRandom.urlsafe_base64(32)
      session[::Calendar::ConnectionsController::STATE_KEY] = state
      redirect_to(::Calendar::Oauth.authorize_url(state, params[:login_hint].presence), allow_other_host: true)
    end

    # GET /oauth/callback?code&state: a matching state stores the tokens of
    # the code; a missing or other state is 400 and stores nothing.
    def create
      return page(:bad_request, alert: t('.state')) unless state_matches?

      ::Calendar::Credential.store!(::Calendar::Oauth.exchange(params[:code].to_s))
      back(notice: t('.connected'))
    rescue ::Calendar::Error, ::ActiveRecord::RecordInvalid
      back(alert: t('.failed'))
    end

    # POST /admin/calendar/disconnect: revokes the refresh token at Google
    # when it can and forgets the tokens either way.
    def destroy
      revoke
      ::Calendar::Credential.delete_all
      back(notice: t('.disconnected'))
    end

    private

    # The state Google sent back equals the one this session issued; the
    # issued one is used up either way.
    def state_matches?
      issued = session.delete(::Calendar::ConnectionsController::STATE_KEY).to_s
      issued.present? && ::ActiveSupport::SecurityUtils.secure_compare(issued, params[:state].to_s)
    end

    # The calendar page, with a flash for this render only.
    def page(status = :ok, **flashes)
      flashes.each { |kind, message| flash.now[kind] = message }
      render(:show, status:, locals: { connected: ::Calendar.connected? })
    end

    # 303 to the calendar page with a flash.
    def back(**flashes) = redirect_to(admin_calendar_path, status: :see_other, flash: flashes)

    # Best-effort revoke: a Google failure must not keep the owner connected.
    def revoke
      credential = ::Calendar::Credential.current
      ::Calendar::Oauth.revoke(credential.refresh_token) if credential
    rescue ::Calendar::Error
      nil
    end
  end
end
