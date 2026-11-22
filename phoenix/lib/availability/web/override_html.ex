defmodule Calendex.Availability.Web.OverrideHTML do
  @moduledoc """
  The `/admin/overrides` page (availability README): overrides
  `#overrides`, rows `#override-<id>` (`December 24, 2026`, `12:00-17:00`,
  `Remove hours`), the zone `#time-zone`, form `#override-form` with
  `override[date]` (`YYYY-MM-DD`), `override[start_time]`,
  `override[end_time]`, `override[kind]` (`add` | `remove`).
  """
  use CalendexWeb, :html

  alias Calendex.Availability.TimeRange
  alias Calendex.Availability.Web.Components

  @kinds [{"Add hours", "add"}, {"Remove hours", "remove"}]
  @labels %{date: "Date", start_time: "From", end_time: "To", kind: "Kind"}

  @doc "Field labels, as the form and its reasons name them."
  @spec labels() :: %{
          date: String.t(),
          start_time: String.t(),
          end_time: String.t(),
          kind: String.t()
        }
  def labels, do: @labels

  @doc "The select's options: each kind's name and value."
  @spec kinds() :: [{String.t(), String.t()}]
  def kinds, do: @kinds

  @doc ~s(How a kind reads on the page: `"add"` → `"Add hours"`.)
  @spec kind_name(String.t()) :: String.t()
  def kind_name(kind) do
    {name, ^kind} = List.keyfind(@kinds, kind, 1)
    name
  end

  @doc "The date overrides, then the form to add one."
  @spec index(map()) :: Phoenix.LiveView.Rendered.t()
  def index(assigns) do
    ~H"""
    <main>
      <Components.header heading={@heading} flash={@flash} />
      <Components.time_zone time_zone={@time_zone} />
      <table id="overrides">
        <tbody>
          <tr :for={override <- @ranges} id={"override-#{override.id}"}>
            <td>{Calendar.strftime(override.date, "%B %d, %Y")}</td>
            <td>{TimeRange.clock(override.start_time)}-{TimeRange.clock(override.end_time)}</td>
            <td>{kind_name(override.kind)}</td>
            <td>
              <Components.delete_button
                action={"/admin/overrides/#{override.id}"}
                id={"delete-override-#{override.id}"}
              />
            </td>
          </tr>
        </tbody>
      </table>
      <Components.errors changeset={@changeset} labels={labels()} />
      <.form
        :let={form}
        for={to_form(@changeset, as: :override)}
        action="/admin/overrides"
        id="override-form"
      >
        <label for={form[:date].id}>{labels().date}</label>
        <input
          type="date"
          name={form[:date].name}
          id={form[:date].id}
          value={form[:date].value}
          required
          autocomplete="off"
        />
        <Components.clock_input field={form[:start_time]} label={labels().start_time} />
        <Components.clock_input field={form[:end_time]} label={labels().end_time} />
        <label for={form[:kind].id}>{labels().kind}</label>
        <select name={form[:kind].name} id={form[:kind].id} autocomplete="off">
          {Phoenix.HTML.Form.options_for_select(kinds(), form[:kind].value)}
        </select>
        <button type="submit">Add</button>
      </.form>
    </main>
    """
  end
end
