# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # A booking as the calendar sees it (calendar §I insert | update): booking
  # builds it from its own record. `id` is the booking id, sent as the Meet
  # createRequest id, so a retried insert asks for the same conference.
  # Times are UTC (.:V4); `email` is the booker, the one invited attendee.
  Invite = ::Data.define(:id, :summary, :start_at, :end_at, :email)
  public_constant :Invite
end
