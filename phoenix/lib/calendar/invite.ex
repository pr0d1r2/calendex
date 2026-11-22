defmodule Calendex.Calendar.Invite do
  @moduledoc """
  A booking as the calendar sees it (calendar §I insert | update): booking
  builds it from its own record. `id` is the booking id, sent as the Meet
  createRequest id, so a retried insert asks for the same conference.
  Times are UTC (.:V4); `email` is the booker, the one invited attendee.
  Callers own the summary: the fake Google fails any insert whose summary
  holds `[fail]`.
  """
  @enforce_keys [:id, :summary, :start_at, :end_at, :email]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: integer() | String.t(),
          summary: String.t(),
          start_at: DateTime.t(),
          end_at: DateTime.t(),
          email: String.t()
        }
end
