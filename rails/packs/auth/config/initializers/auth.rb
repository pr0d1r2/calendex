# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Auth settings from root §I env (PORT), read at boot through the pack's
# auth.yml, so no code reads ENV at run time.
::Rails.application.configure do
  config.x.auth = config_for(::Rails.root.join('packs/auth/config/auth.yml'))
end
