defmodule Calendex.Calendar.ConnectionHTML do
  @moduledoc """
  The `/admin/calendar` page (root §I): `calendar-status` with
  `data-connected`, then `calendar-connect` or `calendar-disconnect-form`,
  then `logout-form`; flashes as `calendar-notice` and `calendar-alert`,
  the ids every build shares (.:V1).
  """
  use CalendexWeb, :html

  alias Calendex.Auth.Components

  @doc "The calendar page: connected or not, and the control for the other."
  @spec show(map()) :: Phoenix.LiveView.Rendered.t()
  def show(assigns) do
    ~H"""
    <main>
      <h1>Google Calendar</h1>
      <p :if={@notice} id="calendar-notice">{@notice}</p>
      <p :if={@alert} id="calendar-alert">{@alert}</p>
      <%= if @connected do %>
        <p id="calendar-status" data-connected="true">
          Connected. Slots leave out your busy times; bookings go to your calendar with a Meet link.
        </p>
        <.form for={%{}} action={~p"/admin/calendar/disconnect"} id="calendar-disconnect-form">
          <button type="submit">Disconnect</button>
        </.form>
      <% else %>
        <p id="calendar-status" data-connected="false">
          Not connected. Slots ignore your calendar; bookings get no calendar event or Meet link.
        </p>
        <a href={~p"/admin/calendar/connect"} id="calendar-connect">Connect Google Calendar</a>
      <% end %>
      <Components.logout_form />
    </main>
    """
  end
end
