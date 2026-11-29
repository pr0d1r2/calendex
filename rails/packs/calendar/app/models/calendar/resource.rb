# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # The Google Calendar JSON the API client sends and reads: the freeBusy
  # query and answer, and the events resource of an invite.
  module Resource
    module_function

    # The freeBusy query for a time range, primary calendar only.
    def free_busy(range)
      { timeMin: range.begin.utc.iso8601, timeMax: range.end.utc.iso8601, items: [{ id: 'primary' }] }
    end

    # The primary calendar's busy list of a freeBusy answer, as UTC ranges;
    # Calendar::Error when it is malformed (.:V5).
    def busy(json)
      ::Calendar::Error.wrapping do
        json.dig('calendars', 'primary', 'busy').to_a.map do |busy|
          ::Time.iso8601(busy['start'])...::Time.iso8601(busy['end'])
        end
      end
    end

    # The events-resource fields an invite sets (update sends these).
    def event(invite)
      times = { start: invite.start_at, end: invite.end_at }.transform_values { |at| { dateTime: at.utc.iso8601 } }
      { summary: invite.summary, **times, attendees: [{ email: invite.email }] }
    end

    # The insert body: the event plus a Meet request keyed by the booking
    # id, so a retried insert asks for the same conference (.:V6).
    def with_meet(invite)
      meet = { createRequest: { requestId: invite.id.to_s, conferenceSolutionKey: { type: 'hangoutsMeet' } } }
      event(invite).merge(conferenceData: meet)
    end
  end
end
