# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/booking'

# The bookings table (booking §I) and its exclusion constraint (.:V2).
::RSpec.describe(::Booking::Booking) do
  include ::ActiveSupport::Testing::TimeHelpers

  let(:offering) { ::BookingSpec.offering    }
  let(:start)    { ::BookingSpec::FIRST      }

  # Makes NoticeJob queue through Solid Queue, as production does (rails C4).
  def on_solid_queue
    adapter = ::ActiveJob::QueueAdapters::SolidQueueAdapter.new
    allow(::Booking::NoticeJob).to(receive(:queue_adapter).and_return(adapter))
  end

  # The Solid Queue NoticeJob rows of that kind this connection sees.
  def notices(kind)
    ::SolidQueue::Job.where(class_name: 'Booking::NoticeJob').to_a.count { |job| job.arguments['arguments'][1] == kind }
  end

  # Makes queueing a NoticeJob fail, as a crash between write and enqueue.
  def failing_enqueue
    allow(::Booking::NoticeJob).to(receive(:perform_later).and_raise(::ActiveJob::EnqueueError))
  end

  # The class of the enqueue error the block raised, or nil.
  def raised
    yield
    nil
  rescue ::ActiveJob::EnqueueError => e
    e.class
  end

  # The payloads of that booking event the block announced, each with
  # whether it came inside a transaction the block opened (.:V8).
  def announced(event, &)
    base = described_class.connection.open_transactions
    seen = []
    listener = ->(*, payload) { seen << [described_class.connection.open_transactions > base, payload] }
    ::ActiveSupport::Notifications.subscribed(listener, ::Booking::EVENTS[event], &)
    seen
  end

  # Runs the block with a listener of that event that raises, as a
  # reminder that cannot be queued.
  def failing_listener(event, &)
    listener = ->(*) { raise(::ActiveJob::EnqueueError) }
    ::ActiveSupport::Notifications.subscribed(listener, ::Booking::EVENTS[event]) { raised(&) }
  end

  # Runs the block in a savepoint, then rolls it back.
  def rolled_back
    described_class.transaction(requires_new: true) do
      yield
      raise(::ActiveRecord::Rollback)
    end
  end

  describe 'validations' do
    subject(:booking) { build(:booking) }

    it { is_expected.to(validate_presence_of(:name)) }
    it { is_expected.to(validate_presence_of(:email)) }
    it { is_expected.to(validate_presence_of(:tz)) }
    it { is_expected.to(validate_presence_of(:start_at)) }
    it { is_expected.to(validate_presence_of(:end_at)) }
    it { is_expected.to(validate_presence_of(:event_type_id)) }
    it { is_expected.to(validate_presence_of(:buffer_before)) }
    it { is_expected.to(validate_presence_of(:buffer_after)) }
    it { is_expected.to(validate_length_of(:token_sha256).is_equal_to(64)) }
    it { is_expected.to(validate_uniqueness_of(:token_sha256)) }
    it { is_expected.to(validate_numericality_of(:sequence).only_integer.is_greater_than_or_equal_to(0)) }

    it 'refuses nil answers' do
      booking.answers = nil
      expect(booking).not_to(be_valid)
    end
  end

  describe '.book!' do
    let(:form) { ::Booking::Request.new(start_at: start.iso8601, tz: 'UTC', name: ' Ada ', email: 'ada@example.com ') }
    let(:placed) { described_class.book!(offering, form) }

    it 'stores the slot with the event type length and buffers' do
      booking = described_class.book!(::BookingSpec.offering(buffer_before_min: 10, buffer_after_min: 5), form).first
      expect(booking.slice(:start_at, :end_at, :buffer_before, :buffer_after).values)
        .to(eq([start, start + 30.minutes, 10.minutes, 5.minutes]))
    end

    it 'stores the booker fields, trimmed' do
      expect(placed.first.slice(:name, :email, :tz).values).to(eq(%w[Ada ada@example.com UTC]))
    end

    it 'keeps only the SHA-256 of the raw token it answers (.:V9)' do
      booking, token = placed
      expect(booking.reload.token_sha256).to(eq(::Digest::SHA256.hexdigest(token)))
    end

    it 'is found by its raw token' do
      booking, token = placed
      expect(described_class.with_token(token)).to(eq(booking))
    end

    # No `connects_to` for Solid Queue: its rows go through the app's own
    # connection, so a job joins the transaction it is queued in (.:V6).
    it 'shares the connection pool with Solid Queue (.:V6)' do
      expect(::SolidQueue::Job.connection_pool).to(equal(::ApplicationRecord.connection_pool))
    end

    it 'queues the confirmation inside the booking transaction (.:V6)' do
      on_solid_queue
      queued = described_class.transaction { placed && notices('confirmation') }
      expect(queued).to(eq(1))
    end

    it 'queues the confirmation with the raw token sealed (.:V9)' do
      on_solid_queue
      booking, token = placed
      id, _kind, sealed = ::SolidQueue::Job.where(class_name: 'Booking::NoticeJob').sole.arguments['arguments']
      expect([id, ::BookingSpec.sealed?(sealed, token)]).to(eq([booking.id, true]))
    end

    it 'stores no booking when its confirmation cannot be queued (.:V6)' do
      failing_enqueue
      expect([raised { placed }, described_class.count]).to(eq([::ActiveJob::EnqueueError, 0]))
    end

    it 'announces booked inside the booking transaction, with SEQUENCE and start (.:V8)' do
      seen = announced(:booked) { placed }
      expect(seen).to(eq([[true, { id: placed.first.id, sequence: 0, start_at: start }]]))
    end

    it 'stores no booking when a listener of booked raises: its reminder is queued with it (.:V8)' do
      expect([failing_listener(:booked) { placed }, described_class.count]).to(eq([::ActiveJob::EnqueueError, 0]))
    end

    it 'rolls the confirmation back with the booking (.:V6)' do
      on_solid_queue
      rolled_back { placed }
      expect([described_class.count, notices('confirmation')]).to(eq([0, 0]))
    end
  end

  describe 'the exclusion constraint (.:V2)' do
    before { ::BookingSpec.book(offering, start, buffer_after: 15.minutes) }

    it 'refuses an overlapping active booking' do
      expect { ::BookingSpec.book(offering, start + 10.minutes) }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end

    it 'counts the buffers' do
      expect { ::BookingSpec.book(offering, start + 40.minutes) }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end

    it 'lets a touching booking in' do
      expect { ::BookingSpec.book(offering, start + 45.minutes) }
        .to(change(described_class, :count).by(1))
    end

    it 'ignores cancelled bookings' do
      described_class.sole.cancel('token')
      expect { ::BookingSpec.book(offering, start) }
        .to(change(described_class, :count).by(1))
    end
  end

  describe '.near' do
    it 'finds active bookings around the range' do
      booking = ::BookingSpec.book(offering, start)
      ::BookingSpec.book(offering, start + 1.hour, cancelled_at: ::Time.current)
      ::BookingSpec.book(offering, start + 3.days)
      expect(described_class.near(start...(start + 1.hour))).to(eq([booking]))
    end
  end

  describe '#padded' do
    it 'is the range the constraint guards' do
      booking = ::BookingSpec.book(offering, start, buffer_before: 5.minutes, buffer_after: 10.minutes)
      expect(booking.padded).to(eq((start - 5.minutes)...(start + 40.minutes)))
    end
  end

  describe '#started?' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    it 'is false before the start' do
      expect(booking.started?(start - 1.second)).to(be(false))
    end

    it 'is true from the start on (booking:V4)' do
      expect(booking.started?(start)).to(be(true))
    end
  end

  describe '#cancel' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    before { travel_to(::BookingSpec::NOW) }

    it 'cancels once, true' do
      expect([booking.cancel('token'), booking.cancelled_at]).to(eq([true, ::BookingSpec::NOW]))
    end

    it 'answers false the second time' do
      booking.cancel('token')
      expect(booking.cancel('token')).to(be(false))
    end

    it 'keeps the first cancel time' do
      booking.cancel('token')
      travel(1.hour)
      booking.cancel('token')
      expect(booking.reload.cancelled_at).to(eq(::BookingSpec::NOW))
    end

    it 'queues the cancel notice inside the cancel transaction (.:V6)' do
      on_solid_queue
      queued = described_class.transaction { booking.cancel('token') && notices('cancel') }
      expect(queued).to(eq(1))
    end

    it 'cancels nothing when its notice cannot be queued (.:V6)' do
      failing_enqueue
      expect([raised { booking.cancel('token') }, booking.reload.cancelled_at]).to(eq([::ActiveJob::EnqueueError, nil]))
    end

    it 'queues no notice the second time' do
      on_solid_queue
      2.times { booking.cancel('token') }
      expect(notices('cancel')).to(eq(1))
    end

    it 'announces cancelled inside the cancel transaction, once (.:V8)' do
      seen = announced(:cancelled) { 2.times { booking.cancel('token') } }
      expect(seen).to(eq([[true, { id: booking.id, sequence: 0, start_at: start }]]))
    end
  end

  describe '#move_to' do
    let(:booking) { ::BookingSpec.book(offering, start) }

    it 'keeps the length and adds one to the sequence (.:V7)' do
      booking.move_to(start + 2.hours, 'token')
      expect(booking.reload.slice(:start_at, :end_at, :sequence).values).to(eq([start + 2.hours, start + 2.5.hours, 1]))
    end

    it 'adds one to the SEQUENCE of the locked row, not of a stale copy (.:V7)' do
      described_class.find(booking.id).move_to(start + 1.hour, 'token')
      booking.move_to(start + 2.hours, 'token')
      expect(booking.sequence).to(eq(2))
    end

    it 'announces rescheduled inside the move transaction, with the new SEQUENCE and start (.:V8)' do
      seen = announced(:rescheduled) { booking.move_to(start + 2.hours, 'token') }
      expect(seen).to(eq([[true, { id: booking.id, sequence: 1, start_at: start + 2.hours }]]))
    end

    it 'moves nothing when a listener of rescheduled raises (.:V8)' do
      failing_listener(:rescheduled) { booking.move_to(start + 2.hours, 'token') }
      expect(booking.reload.slice(:start_at, :sequence).values).to(eq([start, 0]))
    end

    it 'answers true and shows the new times' do
      moved = booking.move_to(start + 2.hours, 'token')
      expect([moved, booking.start_at, booking.sequence]).to(eq([true, start + 2.hours, 1]))
    end

    it 'refuses a taken slot' do
      ::BookingSpec.book(offering, start + 2.hours)
      expect { booking.move_to(start + 2.hours, 'token') }
        .to(raise_error(::ActiveRecord::ExclusionViolation))
    end

    it 'queues the reschedule notice inside the move transaction (.:V6)' do
      on_solid_queue
      queued = described_class.transaction { booking.move_to(start + 2.hours, 'token') && notices('reschedule') }
      expect(queued).to(eq(1))
    end

    it 'moves nothing when its notice cannot be queued (.:V6)' do
      failing_enqueue
      error = raised { booking.move_to(start + 2.hours, 'token') }
      expect([error, booking.reload.start_at]).to(eq([::ActiveJob::EnqueueError, start]))
    end

    it 'rolls the reschedule notice back with the move (.:V6)' do
      on_solid_queue
      booking
      rolled_back { booking.move_to(start + 2.hours, 'token') }
      expect([booking.reload.start_at, notices('reschedule')]).to(eq([start, 0]))
    end

    # A reschedule request read the booking before a cancel committed
    # (.:V9, B5): the move must not shift a cancelled booking.
    context 'when a cancel committed after the booking was read' do
      before { described_class.find(booking.id).update!(cancelled_at: ::BookingSpec::NOW) }

      it 'answers false and moves nothing (.:V9)' do
        moved = booking.move_to(start + 2.hours, 'token')
        expect([moved, described_class.find(booking.id).slice(:start_at, :sequence).values]).to(eq([false, [start, 0]]))
      end

      it 'queues no notice' do
        on_solid_queue
        booking.move_to(start + 2.hours, 'token')
        expect(notices('reschedule')).to(eq(0))
      end
    end
  end

  # Root V2, B8, booking B3: a write's transaction first takes the advisory
  # lock of every UTC date its padded range touches, ascending.
  describe 'the day locks (root B8, B3)' do
    let(:form) { ::Booking::Request.new(start_at: start.iso8601, tz: 'UTC', name: 'Ada', email: 'ada@example.com') }

    # The statements the block sent, transaction control left out: [sql, binds].
    def statements(&)
      sent = []
      ::ActiveSupport::Notifications.subscribed(recorder(sent), 'sql.active_record', &)
      sent.reject { |sql, _| sql.match?(/\A(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/) }
    end

    # A sql.active_record listener adding [sql, binds] to sent. Rails' own
    # catalog reads (name SCHEMA) are left out: the first lock on a fresh
    # connection makes Rails look up the void type (OID 2278) between two
    # locks, which made this suite fail by test order (booking B4).
    def recorder(sent)
      lambda do |*, payload|
        next if payload[:name] == 'SCHEMA'

        binds = payload[:type_casted_binds]
        sent << [payload[:sql], binds.respond_to?(:call) ? binds.call : binds]
      end
    end

    # The dates the leading lock statements name, in order.
    def locked_days(sent)
      locks = sent.take_while { |sql, _| sql == described_class::LOCK_SQL }
      locks.map { |_, binds| binds.first }
    end

    # The advisory lock keys this session holds, as bigints.
    def held_keys
      ::ApplicationRecord.connection.select_values(<<~SQL.squish)
        SELECT (classid::bigint << 32) | objid::bigint FROM pg_locks
        WHERE locktype = 'advisory' AND pid = pg_backend_pid() AND objsubid = 1
      SQL
    end

    it 'is the same SQL in every build' do
      expect(described_class::LOCK_SQL)
        .to(eq("SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || $1::text))"))
    end

    it 'locks the date of the insert first, then inserts' do
      sent = statements { described_class.book!(offering, form) }
      expect([locked_days(sent), sent.map(&:first)])
        .to(match([['2026-12-07'], include(start_with('INSERT INTO "bookings"'))]))
    end

    it 'locks every date a padded range touches, ascending' do
      late = ::Booking::Request.new(start_at: '2026-12-07T23:45:00Z', tz: 'UTC', name: 'Ada', email: 'ada@example.com')
      padded = ::BookingSpec.offering(buffer_before_min: 24 * 60, buffer_after_min: 15)
      expect(locked_days(statements { described_class.book!(padded, late) }))
        .to(eq(%w[2026-12-06 2026-12-07 2026-12-08]))
    end

    it 'leaves out the date a range ends on at midnight' do
      expect(described_class.days(::Time.utc(2026, 12, 7, 23, 30)...::Time.utc(2026, 12, 8)))
        .to(eq([::Date.new(2026, 12, 7)]))
    end

    it 'locks the old and the new dates of a move once each, ascending, then updates' do
      booking = ::BookingSpec.book(offering, start + 2.days)
      sent = statements { booking.move_to(start, 'token') }
      expect([locked_days(sent), sent.map(&:first)])
        .to(match([%w[2026-12-07 2026-12-09], include(start_with('UPDATE "bookings"'))]))
    end

    it 'holds the lock of the date until the transaction ends (pg_locks)' do
      key = ::ApplicationRecord.connection.select_value("SELECT hashtext('calendex:booking:2026-12-07')::bigint")
      held = described_class.locked(start...(start + 30.minutes)) { held_keys }
      expect(held).to(include(key))
    end
  end

  # Two racing writes of overlapping ranges can each wait on the other's
  # uncommitted row in the exclusion check; PostgreSQL then aborts one with
  # 40P01 (.:V2, booking B2). The write runs again, 3 tries in all.
  describe 'a deadlocked write (40P01, booking B2)' do
    let(:form) { ::Booking::Request.new(start_at: start.iso8601, tz: 'UTC', name: 'Ada', email: 'ada@example.com') }

    # Makes the first `times` calls of receiver.method raise Deadlocked.
    def deadlock(receiver, method, times)
      raises = ::Array.new(times) { proc { raise(::ActiveRecord::Deadlocked) } }
      allow(receiver).to(receive(method).and_wrap_original { |call, **fields| (raises.shift || call).call(**fields) })
    end

    it 'books on the third try of the insert' do
      deadlock(described_class, :create!, 2)
      expect { described_class.book!(offering, form) }
        .to(change(described_class, :count).by(1))
    end

    it 'raises Deadlocked after the third' do
      deadlock(described_class, :create!, 3)
      expect { described_class.book!(offering, form) }
        .to(raise_error(::ActiveRecord::Deadlocked))
    end

    it 'moves on the third try of the update, length and sequence kept' do
      booking = ::BookingSpec.book(offering, start)
      deadlock(described_class, :movable, 2)
      booking.move_to(start + 2.hours, 'token')
      expect(booking.reload.slice(:start_at, :end_at, :sequence).values).to(eq([start + 2.hours, start + 2.5.hours, 1]))
    end

    it 'raises Deadlocked after the third try of the move' do
      booking = ::BookingSpec.book(offering, start)
      deadlock(described_class, :movable, 3)
      expect { booking.move_to(start + 2.hours, 'token') }
        .to(raise_error(::ActiveRecord::Deadlocked))
    end
  end

  # The real 40P01: two transactions on their own connections, each holding
  # one uncommitted row and then inserting over the other's. The exclusion
  # check makes each wait on the other; PostgreSQL aborts one (booking B2).
  describe 'PostgreSQL breaking an exclusion-check deadlock', :race do
    self.use_transactional_tests = false

    before { empty }
    after { empty }

    # Empties the table this example commits to.
    def empty = ::ApplicationRecord.connection.truncate_tables('bookings')

    # One racer on its own thread and connection: nil when it committed,
    # else the class of the error it raised.
    def holder(gate, mine, theirs) = ::Thread.new { outcome { cross(gate, mine, theirs) } }

    # nil when the block ran, else the class of what it raised.
    def outcome
      yield && nil
    rescue ::ActiveRecord::ActiveRecordError => e
      e.class
    end

    # One transaction: a row at `mine`, held uncommitted until the other
    # racer holds its own, then a row over `theirs`.
    def cross(gate, mine, theirs)
      described_class.transaction do
        ::BookingSpec.book(offering, mine)
        gate.tap(&:count_down).wait
        ::BookingSpec.book(offering, theirs + 10.minutes)
      end
    end

    it 'raises ActiveRecord::Deadlocked in one of them' do
      gate = ::Concurrent::CountDownLatch.new(2)
      later = start + 2.hours
      outcomes = [holder(gate, start, later), holder(gate, later, start)].map(&:value)
      expect(outcomes).to(contain_exactly(nil, ::ActiveRecord::Deadlocked))
    end
  end
end
