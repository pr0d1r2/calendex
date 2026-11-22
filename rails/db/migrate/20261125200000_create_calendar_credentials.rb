# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The owner's Google credentials of the calendar pack (calendar §I, .:V10):
# one row while connected, none after disconnect.
class CreateCalendarCredentials < ::ActiveRecord::Migration[8.1]
  # The calendar_credentials table.
  def change
    create_table('calendar_credentials', comment: 'Owner Google OAuth tokens, one row while connected (.:V10)') do |t|
      t.text('refresh_token', null: false, comment: 'Active Record Encryption ciphertext of the refresh token (.:V10)')
      t.text('access_token', null: false, comment: 'Bearer token for the calendar API')
      t.datetime('expires_at', null: false, comment: 'When Google said the access token expires')
      t.timestamps
    end
  end
end
