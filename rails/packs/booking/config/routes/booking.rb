# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The booking pack's routes (root §I, booking §I), drawn by config/routes.rb
# after auth and availability. `/:slug` takes one segment of slug
# characters, so it never shadows a two-segment path; `/login`, `/logout`
# and `/up` are drawn before it, and availability refuses those slugs.
slug = /[a-z0-9-]+/
get('admin', to: 'booking/admin/bookings#index', as: :admin)
get('b/:token', to: 'booking/confirmations#show', as: :booking)
post('b/:token/cancel', to: 'booking/cancellations#create', as: :booking_cancel)
get('b/:token/reschedule', to: 'booking/reschedules#new', as: :booking_reschedule)
post('b/:token/reschedule', to: 'booking/reschedules#create')
root(to: 'booking/event_types#index')
get(':slug', to: 'booking/event_types#show', as: :event_type, constraints: { slug: })
post(':slug/bookings', to: 'booking/bookings#create', as: :event_type_bookings, constraints: { slug: })
