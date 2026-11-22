# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Factories live per pack (rails C2); packs-rails adds each pack's
# spec/factories to the definition paths.
::RSpec.configure do |config|
  config.include(::FactoryBot::Syntax::Methods)
end
