# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Magic-link tokens of the auth pack (auth §I, .:V9): only the SHA-256 of
# the token is stored; a token is good once, until it expires.
class CreateLoginTokens < ::ActiveRecord::Migration[8.1]
  # The login_tokens table and its digest index.
  def change
    create_table('login_tokens', comment: 'Owner magic-link tokens, SHA-256 only (.:V9)') do |t|
      t.string('token_sha256', null: false, limit: 64, comment: 'Hex SHA-256 of the mailed token')
      t.datetime('expires_at', null: false, comment: 'Issued at + 15 minutes')
      t.datetime('used_at', comment: 'Set when redeemed; a used token never signs in again')
      t.timestamps
      t.index('token_sha256', unique: true)
    end
  end
end
