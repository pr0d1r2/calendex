# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # /admin/overrides (root §I): hours added to or removed from one date,
  # wall-clock in CALENDEX_TIME_ZONE (availability:T2, availability:V2,
  # .:V3). Form fields override[date], override[start_time],
  # override[end_time], override[kind] (add | remove).
  class OverridesController < ::Availability::RangesController
    private

    def model = ::Availability::DateOverride

    def scope = :override

    def fields = %i[date start_time end_time kind]
  end
end
