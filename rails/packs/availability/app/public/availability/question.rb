# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # One booker question (root §I `answers[<q>]`, <q> = key): key matches
  # [a-z0-9_]+, label is the text shown, required a boolean.
  Question = ::Data.define(:key, :label, :required)
  public_constant :Question
end
