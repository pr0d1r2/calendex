# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Slots
  # The inputs of Slots.compute (slots §I fn):
  # - offering: an Availability::Offering (duration, buffers, min notice,
  #   horizon);
  # - schedule: an Availability::Schedule (owner zone, weekly ranges,
  #   overrides);
  # - busy: Time ranges, end exclusive, that no padded slot may overlap
  #   (Google busy as is; bookings padded by their own buffers, .:V2);
  # - now: a Time;
  # - range: a Date range, both ends in, of local dates in tz;
  # - tz: the booker's zone name (root §I `tz`).
  Query = ::Data.define(:offering, :schedule, :busy, :now, :range, :tz)
  public_constant :Query
end
