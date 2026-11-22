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
end
