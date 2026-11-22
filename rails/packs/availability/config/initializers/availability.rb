# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Availability settings from root §I env (CALENDEX_TIME_ZONE), read at boot
# through the pack's availability.yml, so no code reads ENV at run time. An
# unknown zone stops the boot rather than every slot page.
::Rails.application.configure do
  config.x.availability = config_for(::Rails.root.join('packs/availability/config/availability.yml'))
  ::TZInfo::Timezone.get(config.x.availability.time_zone)
end
