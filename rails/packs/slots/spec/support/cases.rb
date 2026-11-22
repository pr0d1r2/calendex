# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The shared slot cases (slots V3): fixtures/slots/*.json, which the Phoenix
# and Go builds run unchanged. Each case holds the inputs of Slots.compute
# as JSON and the expected slot starts as ISO 8601 UTC strings.
module SlotsSpec
  module_function

  # Every case of fixtures/slots/<name>.json, as parsed JSON.
  def cases(name) = ::JSON.parse(::Rails.root.join("../fixtures/slots/#{name}.json").read)['cases']

  # The Slots::Query of a case.
  def query(json) = ::Slots::Query.new(**inputs(json), **range(json))

  # The offering, schedule, busy and now of a case.
  def inputs(json)
    busy = json['busy'].map { |range| time(range['start'])...time(range['end']) }
    { offering: offering(**json['event_type'].symbolize_keys), schedule: schedule(json), busy:, now: time(json['now']) }
  end

  # The range and tz of a case.
  def range(json)
    first, last = json['range'].values_at('first', 'last')
    { range: ::Date.iso8601(first)..::Date.iso8601(last), tz: json['tz'] }
  end

  # An Availability::Offering with the minutes and days of the case.
  def offering(**minutes)
    ::Availability::Offering.new(id: 1, slug: 'intro-30', name: 'Intro', questions: [], **minutes)
  end

  # The Availability::Schedule of a case.
  def schedule(json)
    weekly = json['weekly'].map { |range| ::Availability::Weekly.new(**range.symbolize_keys) }
    overrides = json['overrides'].map { |range| override(**range.symbolize_keys) }
    ::Availability::Schedule.new(time_zone: json['time_zone'], weekly:, overrides:)
  end

  # An Availability::Override from its JSON fields.
  def override(date:, kind:, **times)
    ::Availability::Override.new(date: ::Date.iso8601(date), kind: kind.to_sym, **times)
  end

  # The Time of an ISO 8601 UTC string.
  def time(iso) = ::Time.iso8601(iso)

  # Slot starts as the ISO 8601 UTC strings the cases expect.
  def iso(starts) = starts.map { |start| start.utc.iso8601 }
end
