# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The calendar pack's public API (calendar §I fn): the owner's Google
# calendar as the other packs see it. Every call goes to Google, uncached
# (.:V5, root C4). Without a connected calendar there is nothing to ask:
# busy is empty and the event calls do nothing and answer nil. A Google
# failure raises Calendar::Error.
module Calendar
  module_function

  # Every calendar table is named calendar_* (calendar §I).
  def table_name_prefix = 'calendar_'

  # Whether the owner connected a Google calendar.
  def connected? = ::Calendar::Credential.exists?

  # Busy intervals within the time range: an Array of UTC Time ranges,
  # end exclusive (.:V3, .:V5).
  def busy(range)
    client = api
    client ? client.busy(range) : []
  end

  # Inserts the Calendar::Invite's event with a Meet link (.:V6): a
  # Calendar::Event, or nil without a connected calendar.
  def insert_event(invite) = api&.insert_event(invite)

  # Moves the event with that id to match the invite (.:V7): a
  # Calendar::Event, or nil without a connected calendar.
  def update_event(id, invite) = api&.update_event(id, invite)

  # Deletes the event with that id (.:V7). Answers nil.
  def delete_event(id) = api&.delete_event(id)

  # The client for the connected credential, or nil.
  def api = ::Calendar::Credential.current&.then { |credential| ::Calendar::Api.new(credential) }
end
