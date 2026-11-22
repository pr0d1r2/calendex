# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Base of every model; packs subclass it (rails C2).
class ApplicationRecord < ::ActiveRecord::Base
  primary_abstract_class
end
