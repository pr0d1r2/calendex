# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The shell draws only /up; each pack draws its own routes (rails C2) from
# its config/routes/<pack>.rb, which packs-rails adds to the draw paths.
# Packs draw in name order; the shell names none of them.
::Rails.application.routes.draw do
  get('up', to: 'health#show', as: :health_check)

  names = ::Rails.application.paths['config/routes'].existent.map { |file| ::File.basename(file, '.rb') }
  names.sort!.each { |name| draw(name) }
end
