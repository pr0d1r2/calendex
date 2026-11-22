# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The shell draws only /up; each pack draws its own routes (rails C2).
::Rails.application.routes.draw do
  get('up', to: 'health#show', as: :health_check)
end
