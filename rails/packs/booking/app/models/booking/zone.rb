# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # The booker's zone of root §I `tz`: an IANA name (`Area/City`, or `UTC`).
  module Zone
    module_function

    # The canonical name of a known zone, or nil.
    def name(value)
      ::TZInfo::Timezone.get(value.to_s).identifier
    rescue ::TZInfo::InvalidTimezoneIdentifier
      nil
    end
  end
end
