# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Calendar settings from root §I env (GOOGLE_*, PORT), read at boot through
# the pack's calendar.yml, so no code reads ENV at run time.
#
# The refresh token is encrypted with Active Record Encryption (.:V10), the
# stack's standard mechanism. Its keys derive from secret_key_base, which
# production sets from CALENDEX_SECRET_KEY (config/environments), so the
# one secret of root §I keys it and no credentials file is needed.
::Rails.application.configure do
  config.x.calendar = config_for(::Rails.root.join('packs/calendar/config/calendar.yml'))

  keys = key_generator
  derive = ->(purpose) { keys.generate_key("calendar/active_record_encryption/#{purpose}", 32).unpack1('H*') }
  config.active_record.encryption.primary_key = derive.call('primary_key')
  config.active_record.encryption.key_derivation_salt = derive.call('key_derivation_salt')
end
