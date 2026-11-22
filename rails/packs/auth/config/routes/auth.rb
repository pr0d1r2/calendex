# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The auth pack's routes (root §I, auth §I), drawn by config/routes.rb.
get('login', to: 'auth/sessions#new', as: :login)
post('login', to: 'auth/sessions#create')
get('login/:token', to: 'auth/sessions#show', as: :login_token)
post('logout', to: 'auth/sessions#destroy', as: :logout)
