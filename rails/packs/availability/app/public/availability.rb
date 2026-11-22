# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The availability pack's public API (availability §I). Other packs read
# event types and the owner's hours through these values only, never the
# records behind them.
module Availability
  module_function

  # The owner's zone (root §I CALENDEX_TIME_ZONE, .:V4): every stored rule
  # and override is wall-clock time in it.
  def time_zone = ::Rails.configuration.x.availability.time_zone

  # Active event types as Availability::Offering, by name (root §I `/`).
  def event_types = ::Availability::EventType.listed.map(&:to_offering)

  # The active event type at /:slug, or nil.
  def event_type(slug) = ::Availability::EventType.listed.find_by(slug: slug.to_s)&.to_offering

  # Any event type by id, active or not (a booking keeps its own), or nil.
  def event_type_by_id(id) = ::Availability::EventType.find_by(id:)&.to_offering

  # The owner's hours for an Availability::Offering (availability §I
  # rules(event_type), .:V3): an Availability::Schedule with every weekly
  # range and the overrides on the dates a slot of it can fall on, today
  # to today + horizon_days in the owner's zone.
  def rules(event_type)
    zone = time_zone
    today = ::Time.current.in_time_zone(zone).to_date
    overrides = ::Availability::DateOverride.listed.where(date: today..(today + event_type.horizon_days))
    weekly = ::Availability::AvailabilityRule.listed.map(&:to_weekly)
    ::Availability::Schedule.new(time_zone: zone, weekly:, overrides: overrides.map(&:to_override))
  end
end
