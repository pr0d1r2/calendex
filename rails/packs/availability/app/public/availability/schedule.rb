# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # What slots needs to place an event type's slots (availability §I
  # rules(event_type), .:V3, .:V4): the zone every time is wall-clock in,
  # the weekly ranges (Availability::Weekly) and the date overrides
  # (Availability::Override). Converting to UTC, DST included, is slots'.
  Schedule = ::Data.define(:time_zone, :weekly, :overrides)
  public_constant :Schedule
end
