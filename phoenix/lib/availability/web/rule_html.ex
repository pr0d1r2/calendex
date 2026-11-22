defmodule Calendex.Availability.Web.RuleHTML do
  @moduledoc """
  The `/admin/availability` page (availability README): weekly ranges
  `#rules`, rows `#rule-<id>` (`Monday` `09:00-17:00`), the zone
  `#time-zone`, form `#rule-form` with `rule[weekday]` (a select, Monday
  first, values 0 Sunday .. 6 Saturday), `rule[start_time]`,
  `rule[end_time]`.
  """
  use CalendexWeb, :html

  alias Calendex.Availability.TimeRange
  alias Calendex.Availability.Web.Components

  @day_names ~w(Sunday Monday Tuesday Wednesday Thursday Friday Saturday)
  @monday_first [1, 2, 3, 4, 5, 6, 0]
  @labels %{weekday: "Weekday", start_time: "From", end_time: "To"}

  @doc "Field labels, as the form and its reasons name them."
  @spec labels() :: %{weekday: String.t(), start_time: String.t(), end_time: String.t()}
  def labels, do: @labels

  @doc "The day name of a weekday, 0 Sunday .. 6 Saturday."
  @spec day_name(0..6) :: String.t()
  def day_name(weekday), do: Enum.at(@day_names, weekday)

  @doc "The select's options: Monday first, each its 0 Sunday .. 6 Saturday value."
  @spec weekdays() :: [{String.t(), 0..6}]
  def weekdays, do: Enum.map(@monday_first, &{day_name(&1), &1})

  @doc "The weekly ranges, then the form to add one."
  @spec index(map()) :: Phoenix.LiveView.Rendered.t()
  def index(assigns) do
    ~H"""
    <main>
      <Components.header heading={@heading} flash={@flash} />
      <Components.time_zone time_zone={@time_zone} />
      <table id="rules">
        <tbody>
          <tr :for={rule <- @ranges} id={"rule-#{rule.id}"}>
            <td>{day_name(rule.weekday)}</td>
            <td>{TimeRange.clock(rule.start_time)}-{TimeRange.clock(rule.end_time)}</td>
            <td>
              <Components.delete_button
                action={"/admin/availability/#{rule.id}"}
                id={"delete-rule-#{rule.id}"}
              />
            </td>
          </tr>
        </tbody>
      </table>
      <Components.errors changeset={@changeset} labels={labels()} />
      <.form
        :let={form}
        for={to_form(@changeset, as: :rule)}
        action="/admin/availability"
        id="rule-form"
      >
        <label for={form[:weekday].id}>{labels().weekday}</label>
        <select name={form[:weekday].name} id={form[:weekday].id} autocomplete="off">
          {Phoenix.HTML.Form.options_for_select(weekdays(), form[:weekday].value)}
        </select>
        <Components.clock_input field={form[:start_time]} label={labels().start_time} />
        <Components.clock_input field={form[:end_time]} label={labels().end_time} />
        <button type="submit">Add</button>
      </.form>
    </main>
    """
  end
end
