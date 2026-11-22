# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The slots pack's public API (slots §I fn): a pure computation, no DB and
# no HTTP. Booking gathers the inputs (availability's values, calendar's
# busy intervals, its own bookings) into a Slots::Query; Slots.compute
# answers the free slot starts (.:V3, .:V4). README.md has the readings
# the other builds copy.
module Slots
  module_function

  # The free slot starts of the Slots::Query: UTC Times, ascending.
  def compute(query) = ::Slots::Computation.new(query).starts
end
