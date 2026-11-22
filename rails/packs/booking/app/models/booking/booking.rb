# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # A booked meeting (booking §I table). Times are UTC (.:V4). The exclusion
  # constraint bookings_no_overlap refuses an active booking whose padded
  # range overlaps another's (.:V2); callers rescue
  # ActiveRecord::ExclusionViolation as "slot taken" (booking:V1), and
  # ActiveRecord::Deadlocked once a write deadlocked on every try (B2).
  class Booking < ::ApplicationRecord
    # Tries of a write PostgreSQL aborts with 40P01 before it is taken (B2).
    TRIES = 3
    public_constant :TRIES

    # One statement per UTC date a write's padded range touches, taken
    # ascending as the transaction's first statements, the same SQL in
    # every build (root V2, root B8, B3): overlapping writes queue on a
    # shared date instead of waiting on each other in the exclusion check.
    LOCK_SQL = "SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))"
    public_constant :LOCK_SQL

    validates :event_type_id, :start_at, :end_at, :buffer_before, :buffer_after, presence: true
    validates :name, :email, :tz, presence: true, length: { maximum: 255 }
    validates :token_sha256, presence: true, uniqueness: true, length: { is: 64 }
    validates :sequence, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :answers, exclusion: { in: [nil] }

    scope :active, -> { where(cancelled_at: nil) }

    # Active bookings whose padded range may touch the time range: what the
    # slot computation must keep free (.:V3).
    scope :near, ->(range) { active.where('start_at < ? AND end_at > ?', range.end + 1.day, range.begin - 1.day) }

    # Books the offering for a valid Booking::Request: [booking, raw token].
    # Raises ActiveRecord::ExclusionViolation when the slot was taken.
    def self.book!(offering, request)
      token = ::Booking::Token.generate
      fields = { **times(offering, request.start_time), **request.to_attributes, event_type_id: offering.id }
      range = (fields[:start_at] - fields[:buffer_before])...(fields[:end_at] + fields[:buffer_after])
      [locked(range) { create!(**fields, token_sha256: ::Booking::Token.digest(token)) }, token]
    end

    # Runs the write in a transaction whose first statements take the
    # advisory lock of every date the ranges touch (LOCK_SQL), retried as
    # #retrying says. The block gets the dates locked.
    def self.locked(*ranges)
      retrying { transaction { yield(lock_days(days(*ranges))) } }
    end

    # Takes the advisory lock of each date, in the order given: the dates.
    def self.lock_days(dates)
      dates.each { |day| connection.select_value(::Booking::Booking::LOCK_SQL, 'Booking Lock', [day.iso8601]) }
    end

    # The UTC dates the end-exclusive time ranges touch, ascending, each
    # once.
    def self.days(*ranges)
      dates = ranges.flat_map { |range| (range.begin.utc.to_date..(range.end.utc - 0.000_001).to_date).to_a }
      dates.uniq!
      dates.sort!
      dates
    end

    # Runs the write again when PostgreSQL broke a deadlock (40P01): two
    # racing writes of overlapping ranges each wait on the other's
    # uncommitted row in the exclusion check, and one is aborted (.:V2,
    # B2). The next try meets the winner as an exclusion violation, or
    # commits. Raises ActiveRecord::Deadlocked after the last try.
    def self.retrying(tries = ::Booking::Booking::TRIES)
      yield
    rescue ::ActiveRecord::Deadlocked
      (tries -= 1).positive? ? retry : raise
    end

    # The booking of a raw token, or nil.
    def self.with_token(token) = find_by(token_sha256: ::Booking::Token.digest(token))

    # Start, end and buffers of an offering's slot at that start.
    def self.times(offering, start_at)
      length, before, after = offering.to_h.values_at(:duration_min, :buffer_before_min, :buffer_after_min)
      { start_at:, end_at: start_at + length.minutes, buffer_before: before.minutes, buffer_after: after.minutes }
    end

    # The range the exclusion constraint guards: buffers included (.:V2).
    def padded = (start_at - buffer_before)...(end_at + buffer_after)

    # Whether the booker cancelled it.
    def cancelled? = cancelled_at.present?

    # Whether its start has passed: the token is gone (.:V9, booking:V4).
    def started?(now = ::Time.current) = start_at <= now

    # Cancels it: true for the one call that did, under a row lock, false
    # for every later or concurrent one.
    def cancel = with_lock { !cancelled? && update!(cancelled_at: ::Time.current) }

    # Moves it to start at that time, same length and buffers, SEQUENCE + 1
    # (.:V7). Raises ActiveRecord::ExclusionViolation when taken.
    def move_to(start_at)
      fields = { start_at:, end_at: start_at + (end_at - self.start_at), sequence: sequence + 1 }
      moved = (start_at - buffer_before)...(fields[:end_at] + buffer_after)
      self.class.locked(padded, moved) { update!(**fields) }
    end
  end
end
