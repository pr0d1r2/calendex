# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The auth pack's public API (auth §I). Admin pages subclass
# Auth::AdminController; any page may ask Auth.owner?(session).
module Auth
  # The one session key auth sets: when the owner redeemed a link, Unix
  # seconds. The server checks it on every request (.:V11, auth:V4).
  SESSION_KEY = 'owner'
  public_constant :SESSION_KEY

  # How long an owner session lasts after sign-in (.:V11).
  SESSION_TTL = 14.days
  public_constant :SESSION_TTL

  module_function

  # The session fields of an owner signed in at that time.
  def signed_in(at = ::Time.current) = { ::Auth::SESSION_KEY => Integer(at) }

  # Whether this session is the owner's, signed in less than SESSION_TTL
  # ago (.:V11). A session without a sign-in time is not.
  def owner?(session)
    signed_at = session[::Auth::SESSION_KEY]
    signed_at.is_a?(::Integer) && ::Time.zone.at(signed_at) > ::Auth::SESSION_TTL.ago
  end
end
