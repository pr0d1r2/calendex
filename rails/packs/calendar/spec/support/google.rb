# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The fake Google's forged responses for WebMock (root C5): specs serve the
# exact bytes of fixtures/google/*.json, the files the fake server serves.
module CalendarSpec
  # Base of both GOOGLE_* settings in test: the fake server's default.
  BASE = 'http://localhost:3110'
  public_constant :BASE

  module_function

  # The bytes of fixtures/google/<name>.json.
  def fixture(name) = ::Rails.root.join("../fixtures/google/#{name}.json").binread

  # A WebMock response serving that fixture.
  def reply(name, status: 200) = { status:, body: fixture(name), headers: { content_type: 'application/json' } }

  # The invite of the event fixture: booking 42, Monday 5 January 2026,
  # 10:00-10:30 UTC.
  def invite
    times = { start_at: ::Time.utc(2026, 1, 5, 10), end_at: ::Time.utc(2026, 1, 5, 10, 30) }
    ::Calendar::Invite.new(id: 42, summary: 'Intro call', **times, email: 'booker@example.com')
  end

  # The insert body that invite sends.
  def insert_body
    times = { start: { dateTime: '2026-01-05T10:00:00Z' }, end: { dateTime: '2026-01-05T10:30:00Z' } }
    meet = { createRequest: { requestId: '42', conferenceSolutionKey: { type: 'hangoutsMeet' } } }
    { summary: 'Intro call', **times, attendees: [{ email: 'booker@example.com' }], conferenceData: meet }
  end

  # The Calendar::Event of event.json.
  def event = ::Calendar::Event.new(id: 'fakeevent0000000000000000', meet_url: 'https://meet.google.com/aaa-bbbb-ccc')
end
