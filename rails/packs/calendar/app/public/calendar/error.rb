# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # Google failed (calendar §I "| error"): unreachable, over the 2 s timeout
  # (calendar:V3, .:V5), a non-2xx answer, or a 401 after the one refresh
  # (calendar:V2). Callers decide: the slot page shows slots without
  # external busy, a booking POST answers 503, the insert job retries.
  class Error < ::StandardError; end
end
