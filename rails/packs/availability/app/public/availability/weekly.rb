# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # One weekly range (availability §I `availability_rules`): weekday
  # 0 Sunday .. 6 Saturday; start_time and end_time "HH:MM" wall-clock in
  # Availability.time_zone, end exclusive (.:V4).
  Weekly = ::Data.define(:weekday, :start_time, :end_time)
  public_constant :Weekly
end
