# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Mail settings from root §I env (CALENDEX_OWNER_EMAIL, SMTP_URL), read at
# boot through the pack's mailing.yml, so no code reads ENV at run time.
::Rails.application.configure do
  config.x.mailing = config_for(::Rails.root.join('packs/mail/config/mailing.yml'))
end
