# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Booking settings from root §I env (PORT), read at boot through the pack's
# booking.yml, so no code reads ENV at run time.
::Rails.application.configure do
  config.x.booking = config_for(::Rails.root.join('packs/booking/config/booking.yml'))
  # /b/:token and the pages below it hold the booker's token: logged and
  # redirected to as [FILTERED] (.:V9).
  config.filter_redirect << %r{\A(?:https?://[^/]+)?/b/}
end
