# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # /admin/availability (root §I): the owner's weekly hours, wall-clock in
  # CALENDEX_TIME_ZONE (availability:T2, availability:V2, .:V4). Form
  # fields rule[weekday], rule[start_time], rule[end_time].
  class RulesController < ::Availability::RangesController
    private

    def model = ::Availability::AvailabilityRule

    def scope = :rule

    def fields = %i[weekday start_time end_time]
  end
end
