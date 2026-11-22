# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The availability pack's routes (root §I `/admin/*`, availability §I),
# drawn by config/routes.rb. Weekly rules live at /admin/availability.
scope('admin', as: 'admin', module: 'availability') do
  resources(:event_types, except: :show)
  resources(:rules, path: 'availability', only: %i[index create destroy])
  resources(:overrides, only: %i[index create destroy])
end
