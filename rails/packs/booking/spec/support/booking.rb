# frozen_string_literal: true

# SPDX-License-Identifier: MIT
::RSpec::Matchers.define_negated_matcher(:not_include, :include)

# The booking specs' world: "now" is Monday 30 November 2026, 08:00 UTC; the
# owner (Europe/Warsaw, UTC+1 in December) works Monday to Friday
# 09:00-17:00; event type intro-30 lasts 30 minutes. The spec week starts
# Monday 7 December 2026, whose first slot is 09:00 Warsaw = 08:00 UTC,
# button id slot-1796630400.
module BookingSpec
  NOW = ::Time.utc(2026, 11, 30, 8)
  public_constant :NOW

  WEEK = ::Date.new(2026, 12, 7)
  public_constant :WEEK

  FIRST = ::Time.utc(2026, 12, 7, 8)
  public_constant :FIRST

  FIRST_ID = '1796630400'
  public_constant :FIRST_ID

  BUSY_URL = 'http://localhost:3110/calendar/v3/freeBusy'
  public_constant :BUSY_URL

  EVENTS_URL = 'http://localhost:3110/calendar/v3/calendars/primary/events'
  public_constant :EVENTS_URL

  OFFERING = {
    id: 1,
    slug: 'intro-30',
    name: 'Intro call',
    duration_min: 30,
    buffer_before_min: 0,
    buffer_after_min: 0,
    min_notice_min: 0,
    horizon_days: 60,
    questions: []
  }.freeze
  public_constant :OFFERING

  module_function

  # A WebMock response serving the exact bytes of fixtures/google/<name>.json
  # (root C5).
  def google(name, status: 200)
    body = ::Rails.root.join("../fixtures/google/#{name}.json").binread
    { status:, body:, headers: { content_type: 'application/json' } }
  end

  # The owner's weekly hours and an active event type: its Offering.
  def seed(**event_type)
    (1..5).each { |weekday| ::FactoryBot.create(:availability_rule, weekday:) }
    record = ::FactoryBot.create(:availability_event_type, slug: 'intro-30', **event_type)
    ::Availability.event_type_by_id(record.id)
  end

  # An Offering value with the spec defaults.
  def offering(**fields) = ::Availability::Offering.new(**::BookingSpec::OFFERING, **fields)

  # A booking factory row for the offering at that start.
  def book(offering, start_at, **fields)
    ::FactoryBot.create(:booking, event_type_id: offering.id, **::Booking::Booking.times(offering, start_at), **fields)
  end

  # A Booking::Week of the spec Monday holding those starts.
  def week(starts, offering: ::BookingSpec.offering, zone: 'UTC', google_down: false)
    ::Booking::Week.new(offering:, tz: zone, first: ::BookingSpec::WEEK, starts:, google_down:)
  end

  # What the Rails log got while the block ran.
  def logged
    ::Rails.logger.broadcast_to(sink = ::Logger.new(io = ::StringIO.new))
    yield
    io.string
  ensure
    ::Rails.logger.stop_broadcasting_to(sink)
  end

  # Whether a sealed job argument opens to that token (.:V9).
  def sealed?(sealed, token) = ::Booking::Token.unseal(sealed) == token
end
