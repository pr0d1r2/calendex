# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The calendar pack's routes (root §I, calendar §I), drawn by config/routes.rb.
get('admin/calendar', to: 'calendar/connections#show', as: :admin_calendar)
get('admin/calendar/connect', to: 'calendar/connections#new', as: :admin_calendar_connect)
post('admin/calendar/disconnect', to: 'calendar/connections#destroy', as: :admin_calendar_disconnect)
get('oauth/callback', to: 'calendar/connections#create', as: :oauth_callback)
