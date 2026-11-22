# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Slots
  # A [from, to) range of minutes of the owner's local day: a weekly range
  # or an override, wall-clock (.:V3, .:V4).
  Span =
    ::Data.define(:from, :to) do
      # The Span of an Availability::Weekly or Availability::Override.
      def self.of(range) = new(from: minutes(range.start_time), to: minutes(range.end_time))

      # The minutes of the day of "HH:MM".
      def self.minutes(clock)
        hours, minutes = clock.split(':')
        (Integer(hours, 10) * 60) + Integer(minutes, 10)
      end

      # Whether the other Span, starting no earlier, overlaps or touches this.
      def reaches?(other) = other.from <= to

      # This Span stretched over the other one it reaches.
      def join(other) = with(to: [to, other.to].max)

      # Whether [start, finish) overlaps this Span; touching ends do not.
      def overlaps?(start, finish) = start < to && from < finish

      # The slot starts on this Span's grid: one per length from its start,
      # each ending by its end.
      def grid(length) = from.step(to - length, length).to_a
    end
  public_constant :Span
end
