# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# The calendar API as the connected owner (calendar §I fn, calendar:V2).
::RSpec.describe(::Calendar::Api) do
  subject(:api) { described_class.new(credential) }

  let(:credential) { create(:calendar_credential, access_token: 'ya29.good', refresh_token: '1//r') }
  let(:week)       { ::Time.utc(2026, 1, 5)...::Time.utc(2026, 1, 12)                               }
  let(:invite)     { ::CalendarSpec.invite                                                          }

  # The API URL of a path.
  def api_url(path) = "#{::CalendarSpec::BASE}/calendar/v3#{path}"

  # The insert URL, with the Meet conference requested.
  def insert_url = api_url('/calendars/primary/events?conferenceDataVersion=1')

  # Stubs a call to the path made with that access token.
  def as(token, verb, path) = stub_request(verb, api_url(path)).with(headers: { authorization: "Bearer #{token}" })

  # Stubs an event call with the current token, expecting that body.
  def event_call(verb, path, body) = as('ya29.good', verb, path).with(body:).to_return(::CalendarSpec.reply('event'))

  # Stubs freeBusy for that access token, answering the fixture or a status.
  def free_busy(token, fixture = 'freebusy', status: 200)
    as(token, :post, '/freeBusy').to_return(::CalendarSpec.reply(fixture, status:))
  end

  # Busy for the week, nil when it raised Calendar::Error.
  def failing_busy
    api.busy(week)
  rescue ::Calendar::Error
    nil
  end

  describe '#busy' do
    it 'asks free/busy of the primary calendar for the range' do
      query = { timeMin: '2026-01-05T00:00:00Z', timeMax: '2026-01-12T00:00:00Z', items: [{ id: 'primary' }] }
      call = free_busy('ya29.good').with(body: query)
      api.busy(week)
      expect(call).to(have_been_requested)
    end

    it 'answers the fixture busy list as UTC ranges (.:V5)' do
      free_busy('ya29.good')
      expect(api.busy(week).first).to(eq(::Time.utc(2026, 1, 5, 10)...::Time.utc(2026, 1, 5, 11)))
    end

    it 'answers every busy interval of the fixture week' do
      free_busy('ya29.good')
      expect(api.busy(week).size).to(eq(5))
    end

    it 'answers no busy when Google lists none for the calendar' do
      as('ya29.good', :post, '/freeBusy').to_return(status: 200, body: '{"calendars":{}}')
      expect(api.busy(week)).to(eq([]))
    end

    it 'raises Calendar::Error for a malformed busy list (.:V5)' do
      body = '{"calendars":{"primary":{"busy":[{"start":"x"}]}}}'
      as('ya29.good', :post, '/freeBusy').to_return(status: 200, body:)
      expect { api.busy(week) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error on a 500' do
      free_busy('ya29.good', 'error-500', status: 500)
      expect { api.busy(week) }
        .to(raise_error(::Calendar::Error, 'Google answered 500'))
    end
  end

  describe 'an expired access token (calendar:V2, .:V10)' do
    let(:refresh) { stub_request(:post, "#{::CalendarSpec::BASE}/token").to_return(::CalendarSpec.reply('token')) }

    before do
      free_busy('ya29.good', 'error-401', status: 401)
      refresh
    end

    it 'refreshes once and retries with the new token' do
      free_busy('ya29.fake-access-token')
      expect(api.busy(week).size).to(eq(5))
    end

    it 'keeps the refreshed token' do
      free_busy('ya29.fake-access-token')
      api.busy(week)
      expect(credential.reload.access_token).to(eq('ya29.fake-access-token'))
    end

    it 'raises Calendar::Error on a second 401' do
      free_busy('ya29.fake-access-token', 'error-401', status: 401)
      expect { api.busy(week) }
        .to(raise_error(::Calendar::Error, 'Google answered 401'))
    end

    it 'refreshes no more than once, so it never loops' do
      free_busy('ya29.fake-access-token', 'error-401', status: 401)
      failing_busy
      expect(refresh).to(have_been_requested.once)
    end

    it 'raises Calendar::Error when the refresh answers a malformed token (.:V6)' do
      stub_request(:post, "#{::CalendarSpec::BASE}/token").to_return(status: 200, body: '{"access_token":"a"}')
      expect { api.busy(week) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error when the refresh is refused' do
      stub_request(:post, "#{::CalendarSpec::BASE}/token").to_return(status: 400, body: '{"error":"invalid_grant"}')
      expect { api.busy(week) }
        .to(raise_error(::Calendar::Error, 'Google answered 400'))
    end
  end

  describe '#insert_event' do
    it 'inserts the event with a Meet request keyed by the booking id (.:V6)' do
      call = event_call(:post, '/calendars/primary/events?conferenceDataVersion=1', ::CalendarSpec.insert_body)
      api.insert_event(invite)
      expect(call).to(have_been_requested)
    end

    it 'answers the event id and Meet link' do
      stub_request(:post, insert_url).to_return(::CalendarSpec.reply('event'))
      expect(api.insert_event(invite)).to(eq(::CalendarSpec.event))
    end

    it 'raises Calendar::Error when the reply has no event id (.:V6)' do
      stub_request(:post, insert_url).to_return(status: 200, body: '{"hangoutLink":5}')
      expect { api.insert_event(invite) }
        .to(raise_error(::Calendar::Error, 'Google answered malformed data'))
    end

    it 'raises Calendar::Error when Google fails the insert (.:V6)' do
      stub_request(:post, insert_url).to_return(::CalendarSpec.reply('error-500', status: 500))
      expect { api.insert_event(invite) }
        .to(raise_error(::Calendar::Error))
    end
  end

  describe '#update_event' do
    it 'patches the event, escaping its id, to the invite (.:V7)' do
      call = event_call(:patch, '/calendars/primary/events/ev%2F1', ::CalendarSpec.insert_body.except(:conferenceData))
      api.update_event('ev/1', invite)
      expect(call).to(have_been_requested)
    end

    it 'answers the updated event' do
      stub_request(:patch, api_url('/calendars/primary/events/e')).to_return(::CalendarSpec.reply('event'))
      expect(api.update_event('e', invite)).to(eq(::CalendarSpec.event))
    end
  end

  describe '#delete_event' do
    it 'deletes the event (.:V7)' do
      call = as('ya29.good', :delete, '/calendars/primary/events/e').to_return(status: 204)
      api.delete_event('e')
      expect(call).to(have_been_requested)
    end

    it 'answers nil' do
      stub_request(:delete, api_url('/calendars/primary/events/e')).to_return(status: 204)
      expect(api.delete_event('e')).to(be_nil)
    end

    it 'takes a 404 or 410 as done: the event is gone already (.:V6)' do
      stub_request(:delete, api_url('/calendars/primary/events/e')).to_return({ status: 404 }, { status: 410 })
      expect([api.delete_event('e'), api.delete_event('e')]).to(eq([nil, nil]))
    end

    it 'raises Calendar::Error on any other failure' do
      as('ya29.good', :delete, '/calendars/primary/events/e').to_return(::CalendarSpec.reply('error-500', status: 500))
      expect { api.delete_event('e') }
        .to(raise_error(::Calendar::Error, 'Google answered 500'))
    end
  end
end
