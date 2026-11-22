# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The calendar pack's public API (calendar §I): the owner's Google calendar
# as the other packs see it.
module Calendar
  module_function

  # Every calendar table is named calendar_* (calendar §I).
  def table_name_prefix = 'calendar_'
end
