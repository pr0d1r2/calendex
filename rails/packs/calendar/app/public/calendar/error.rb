# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Calendar
  # Google failed (calendar §I "| error"): unreachable, over the 2 s timeout
  # (calendar:V3, .:V5), a non-2xx answer, a 401 after the one refresh
  # (calendar:V2), or a reply the client cannot read (.:V6). Callers
  # decide: the slot page shows slots without external busy, a booking POST
  # answers 503, the notice job retries.
  class Error < ::StandardError
    # What reading a malformed reply raises: a wrong JSON type, a bad time
    # or number, a token the credential refuses.
    MALFORMED = [::TypeError, ::ArgumentError, ::NoMethodError, ::ActiveRecord::RecordInvalid].freeze
    public_constant :MALFORMED

    # The block's value; a MALFORMED error inside it becomes a
    # Calendar::Error, its cause kept.
    def self.wrapping
      yield
    rescue *::Calendar::Error::MALFORMED
      raise(self, 'Google answered malformed data')
    end
  end
end
