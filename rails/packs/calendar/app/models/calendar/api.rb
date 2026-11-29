# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # The calendar API as the connected owner (calendar §I fn): free/busy and
  # event insert | update | delete on the primary calendar at
  # GOOGLE_API_BASE. A 401 gets one refresh and one retry; a second 401 is
  # a Calendar::Error, never another refresh (calendar:V2, .:V10).
  class Api
    EVENTS = '/calendars/primary/events'
    public_constant :EVENTS

    # Statuses of a delete whose event is gone: done, not failed (.:V6).
    GONE = [404, 410].freeze
    public_constant :GONE

    def initialize(credential)
      @credential = credential
    end

    # Busy intervals in the range, as UTC time ranges (.:V5).
    def busy(range)
      ::Calendar::Resource.busy(call(:post, '/freeBusy', ::Calendar::Resource.free_busy(range)))
    end

    # Inserts the invite's event with a Meet link (.:V6).
    def insert_event(invite)
      path = "#{::Calendar::Api::EVENTS}?conferenceDataVersion=1"
      ::Calendar::Event.from(call(:post, path, ::Calendar::Resource.with_meet(invite)))
    end

    # Moves or renames the event to match the invite (.:V7).
    def update_event(id, invite)
      ::Calendar::Event.from(call(:patch, path(id), ::Calendar::Resource.event(invite)))
    end

    # Deletes the event (.:V7); one Google no longer has, 404 or 410, is
    # deleted already (.:V6). Answers nil.
    def delete_event(id)
      reply = exchange(:delete, path(id))
      reply.json! if ::Calendar::Api::GONE.exclude?(reply.status)
      nil
    end

    private

    # The 2xx JSON of a call, refreshing once on 401.
    def call(verb, path, body = nil) = exchange(verb, path, body).json!

    # The Reply of a call, refreshing once on 401.
    def exchange(verb, path, body = nil)
      request = ::Calendar::Http.json(verb, "#{::Rails.configuration.x.calendar.api_base}/calendar/v3#{path}", body)
      reply = attempt(request)
      reply.status == 401 ? refreshed(request) : reply
    end

    # The request again after one refresh of the access token.
    def refreshed(request)
      @credential.renew(::Calendar::Oauth.refresh(@credential.refresh_token))
      attempt(request)
    end

    # The request sent with the current access token.
    def attempt(request) = ::Calendar::Http.perform(::Calendar::Http.bearer(request, @credential.access_token))

    # An event's path below the API base.
    def path(id) = "#{::Calendar::Api::EVENTS}/#{::ERB::Util.url_encode(id)}"
  end
end
