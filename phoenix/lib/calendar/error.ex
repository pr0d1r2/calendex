defmodule Calendex.Calendar.Error do
  @moduledoc """
  Google failed (calendar §I "| error"): unreachable, over the 2 s timeout
  (calendar:V3, .:V5), a body that is not JSON, a non-2xx answer, or a 401
  after the one refresh (calendar:V2). Callers decide: the slot page shows
  slots without external busy, a booking POST answers 503, the insert job
  retries. `reason` keeps the transport's cause, or `{:status, status}`
  for a non-2xx answer, so a caller may tell a gone event (404, 410).
  """
  defexception [:message, :reason]

  @type t :: %__MODULE__{message: String.t(), reason: term()}
end
