# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # Weekly hours (availability §I `availability_rules`): on every
  # `weekday` (0 Sunday .. 6 Saturday, as Ruby, PostgreSQL and Go count),
  # the owner is free from start_time to end_time, local wall-clock.
  class AvailabilityRule < ::ApplicationRecord
    include ::Availability::TimeRange

    validates :weekday, presence: true, numericality: { only_integer: true, in: 0..6 }

    # As the admin page and slots read them: by weekday, then start.
    scope :listed, -> { order(:weekday, :start_time) }

    # The value other packs read (availability §I).
    def to_weekly = ::Availability::Weekly.new(weekday:, start_time: start_clock, end_time: end_clock)

    private

    def siblings = self.class.where(weekday:)
  end
end
