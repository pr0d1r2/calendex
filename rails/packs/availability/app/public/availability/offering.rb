# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # An event type as the booker side sees it (availability §I): what slots
  # computes with (.:V3) and booking shows. Minutes and days as stored;
  # questions a list of Availability::Question.
  Offering = ::Data.define(
    :id, :slug, :name, :duration_min, :buffer_before_min, :buffer_after_min, :min_notice_min, :horizon_days, :questions
  )
  public_constant :Offering
end
