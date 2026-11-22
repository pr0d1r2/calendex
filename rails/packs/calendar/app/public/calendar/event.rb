# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # A calendar event Google holds (calendar §I): its id, for update and
  # delete, and its Meet link (.:V6), nil when Google made none.
  Event =
    ::Data.define(:id, :meet_url) do
      # The event of a Google events resource.
      def self.from(json) = new(id: json['id'], meet_url: json['hangoutLink'])
    end
  public_constant :Event
end
