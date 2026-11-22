defmodule Calendex.Booking.Web.ProblemHTML do
  @moduledoc """
  The one page every booker refusal renders (booking README): `#problem`
  with the reason and a link back to `/`. The status is the caller's.
  """
  use CalendexWeb, :html

  @doc "The reason and the way back."
  @spec show(map()) :: Phoenix.LiveView.Rendered.t()
  def show(assigns) do
    ~H"""
    <main>
      <p id="problem">{@message}</p>
      <p><a href="/">Back to the start</a></p>
    </main>
    """
  end
end
