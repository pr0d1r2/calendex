# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Base of every controller; packs subclass it (rails C2).
class ApplicationController < ::ActionController::Base
  stale_when_importmap_changes
end
