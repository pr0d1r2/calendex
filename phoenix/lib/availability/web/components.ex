defmodule Calendex.Availability.Web.Components do
  @moduledoc """
  The pieces every availability admin page shares (availability README):
  the header with `#admin-nav`, the sign-out form, the `h1` and the flash
  notice `#notice`; the refused save's reasons as `#errors`.
  """
  use CalendexWeb, :html

  alias Calendex.Availability.TimeRange

  @doc "The page title for a heading: `\"Event types - Calendex\"`."
  @spec title(String.t()) :: String.t()
  def title(heading), do: "#{heading} - Calendex"

  attr :heading, :string, required: true
  attr :flash, :map, required: true

  @doc "Admin nav, sign-out form, heading and the flash notice."
  @spec header(map()) :: Phoenix.LiveView.Rendered.t()
  def header(assigns) do
    assigns = assign(assigns, :notice, Phoenix.Flash.get(assigns.flash, :info))

    ~H"""
    <header>
      <nav id="admin-nav">
        <a href="/admin">Bookings</a>
        <a href="/admin/event_types">Event types</a>
        <a href="/admin/availability">Weekly availability</a>
        <a href="/admin/overrides">Date overrides</a>
        <a href="/admin/calendar">Calendar</a>
      </nav>
      <Calendex.Auth.Components.logout_form />
    </header>
    <h1>{@heading}</h1>
    <p :if={@notice} id="notice">{@notice}</p>
    """
  end

  attr :time_zone, :string, required: true

  @doc "Which zone a range page's hours are in, as `#time-zone` (.:V4)."
  @spec time_zone(map()) :: Phoenix.LiveView.Rendered.t()
  def time_zone(assigns) do
    ~H"""
    <p id="time-zone">Times are wall-clock in {@time_zone}.</p>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true

  @doc "A labelled `HH:MM` input of a range form."
  @spec clock_input(map()) :: Phoenix.LiveView.Rendered.t()
  def clock_input(assigns) do
    ~H"""
    <label for={@field.id}>{@label}</label>
    <input
      type="time"
      name={@field.name}
      id={@field.id}
      value={clock_value(@field.value)}
      required
      autocomplete="off"
    />
    """
  end

  @doc ~s(A time input's value: a cast time as `"HH:MM"`, what the form sent as sent.)
  @spec clock_value(Time.t() | String.t() | nil) :: String.t() | nil
  def clock_value(%Time{} = time), do: TimeRange.clock(time)
  def clock_value(value), do: value

  attr :action, :string, required: true
  attr :id, :string, required: true

  @doc "The Delete button of one row: DELETE `action` as form `id`, CSRF token included."
  @spec delete_button(map()) :: Phoenix.LiveView.Rendered.t()
  def delete_button(assigns) do
    ~H"""
    <.form for={%{}} action={@action} method="delete" id={@id}>
      <button type="submit">Delete</button>
    </.form>
    """
  end

  attr :changeset, Ecto.Changeset, required: true
  attr :labels, :map, required: true

  @doc "Why a save was refused, one reason per item, field labels first."
  @spec errors(map()) :: Phoenix.LiveView.Rendered.t()
  def errors(assigns) do
    assigns = assign(assigns, :messages, messages(assigns.changeset, assigns.labels))

    ~H"""
    <ul :if={@messages != []} id="errors">
      <li :for={message <- @messages}>{message}</li>
    </ul>
    """
  end

  @doc "A changeset's reasons as sentences, in the order they were found."
  @spec messages(Ecto.Changeset.t(), map()) :: [String.t()]
  def messages(%Ecto.Changeset{action: nil}, _labels), do: []

  def messages(%Ecto.Changeset{errors: errors}, labels) do
    errors
    |> Enum.reverse()
    |> Enum.map(&message(&1, labels))
  end

  defp message({:base, {text, opts}}, _labels), do: interpolate(text, opts)

  defp message({field, {text, opts}}, labels) do
    "#{Map.fetch!(labels, field)} #{interpolate(text, opts)}"
  end

  defp interpolate(text, opts), do: Enum.reduce(opts, text, &replace/2)

  defp replace({key, value}, text) when is_binary(value) or is_number(value) do
    String.replace(text, "%{#{key}}", to_string(value))
  end

  defp replace(_opt, text), do: text
end
