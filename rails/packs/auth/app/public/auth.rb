# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The auth pack's public API (auth §I). Admin pages subclass
# Auth::AdminController; any page may ask Auth.owner?(session).
module Auth
  # The one session key auth sets: true once the owner redeemed a link.
  SESSION_KEY = 'owner'
  public_constant :SESSION_KEY

  module_function

  # Whether this session is the owner's (.:V11).
  def owner?(session) = session[::Auth::SESSION_KEY] == true
end
