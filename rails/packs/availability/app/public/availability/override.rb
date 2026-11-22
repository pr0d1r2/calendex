# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # One date override (availability §I `date_overrides`, .:V3): on `date`
  # (a Date in Availability.time_zone), kind :add opens and :remove closes
  # start_time..end_time, "HH:MM" wall-clock, end exclusive (.:V4).
  Override = ::Data.define(:date, :start_time, :end_time, :kind)
  public_constant :Override
end
