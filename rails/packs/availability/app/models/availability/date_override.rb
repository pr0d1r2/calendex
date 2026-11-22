# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # Hours added to or removed from one local date (availability §I
  # `date_overrides`, .:V3): `add` opens start_time..end_time on `date`
  # whatever the weekly rules say; `remove` closes it, and wins over both.
  class DateOverride < ::ApplicationRecord
    include ::Availability::TimeRange

    KINDS = %w[add remove].freeze
    public_constant :KINDS

    validates :date, presence: true
    validates :kind, presence: true, inclusion: { in: ::Availability::DateOverride::KINDS }

    # As the admin page and slots read them: by date, then start.
    scope :listed, -> { order(:date, :start_time) }

    # The value other packs read (availability §I).
    def to_override
      ::Availability::Override.new(date:, start_time: start_clock, end_time: end_clock, kind: kind.to_sym)
    end

    private

    # Ranges of the same kind on the same date may not overlap.
    def siblings = self.class.where(date:, kind:)
  end
end
