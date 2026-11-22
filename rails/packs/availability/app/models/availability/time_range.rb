# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # A wall-clock range [start_time, end_time) within one local day
  # (availability:V1, availability:V2): stored as the owner typed it, in
  # CALENDEX_TIME_ZONE, never shifted by the app's zone (.:V4). It may not
  # overlap another range of its siblings; touching ends do not overlap.
  module TimeRange
    extend ::ActiveSupport::Concern

    # How a wall-clock time is written in values and pages: "09:00".
    CLOCK = '%H:%M'
    public_constant :CLOCK

    included do
      self.skip_time_zone_conversion_for_attributes = %i[start_time end_time]

      validates :start_time, :end_time, presence: true
      validate :starts_before_end
      validate :overlaps_no_sibling
    end

    # "HH:MM" of start_time.
    def start_clock = start_time.strftime(::Availability::TimeRange::CLOCK)

    # "HH:MM" of end_time.
    def end_clock = end_time.strftime(::Availability::TimeRange::CLOCK)

    private

    def starts_before_end
      errors.add(:end_time, :after_start) if start_time && end_time && start_time >= end_time
    end

    def overlaps_no_sibling
      errors.add(:base, :overlap) if errors.none? && overlapping.exists?
    end

    def overlapping
      table = self.class.arel_table
      siblings.where.not(id:).where(table[:start_time].lt(end_time)).where(table[:end_time].gt(start_time))
    end
  end
end
