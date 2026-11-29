# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # A calendar event Google holds (calendar §I): its id, for update and
  # delete, and its Meet link (.:V6), nil when Google made none.
  Event =
    ::Data.define(:id, :meet_url) do
      # The event of a Google events resource; Calendar::Error when the id
      # or Meet link is not a string.
      def self.from(json)
        ::Calendar::Error.wrapping { new(id: json['id'].to_str, meet_url: json['hangoutLink']&.to_str) }
      end
    end
  public_constant :Event
end
