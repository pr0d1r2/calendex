defmodule Calendex.Availability.Web.EventTypeHTML do
  @moduledoc """
  `/admin/event_types` pages (availability README): the list
  `#event-types` with rows `#event-type-<id>`, the link `#new-event-type`,
  and one form `#event-type-form` for new and edit. PATCH and DELETE
  travel as POST with `_method` (`Plug.MethodOverride`).
  """
  use CalendexWeb, :html

  alias Calendex.Availability.Web.Components

  @labels %{
    name: "Name",
    slug: "Slug",
    duration_min: "Duration (minutes)",
    buffer_before_min: "Buffer before (minutes)",
    buffer_after_min: "Buffer after (minutes)",
    min_notice_min: "Minimum notice (minutes)",
    horizon_days: "Horizon (days)",
    questions: "Questions",
    questions_text: "Questions (one per line, end with * if required)",
    active: "Active"
  }

  @type labels :: %{
          name: String.t(),
          slug: String.t(),
          duration_min: String.t(),
          buffer_before_min: String.t(),
          buffer_after_min: String.t(),
          min_notice_min: String.t(),
          horizon_days: String.t(),
          questions: String.t(),
          questions_text: String.t(),
          active: String.t()
        }

  @doc "Field labels, as the form and its reasons name them."
  @spec labels() :: labels()
  def labels, do: @labels

  @doc "Every event type, active or not."
  @spec index(map()) :: Phoenix.LiveView.Rendered.t()
  def index(assigns) do
    ~H"""
    <main>
      <Components.header heading="Event types" flash={@flash} />
      <p><a href="/admin/event_types/new" id="new-event-type">New event type</a></p>
      <table id="event-types">
        <thead>
          <tr>
            <th>Name</th>
            <th>Slug</th>
            <th>Duration</th>
            <th>State</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          <tr :for={event_type <- @event_types} id={"event-type-#{event_type.id}"}>
            <td><a href={"/admin/event_types/#{event_type.id}/edit"}>{event_type.name}</a></td>
            <td><a href={"/#{event_type.slug}"}>{event_type.slug}</a></td>
            <td>{minutes(event_type.duration_min)}</td>
            <td>{state(event_type.active)}</td>
            <td>
              <Components.delete_button
                action={"/admin/event_types/#{event_type.id}"}
                id={"delete-event-type-#{event_type.id}"}
              />
            </td>
          </tr>
        </tbody>
      </table>
    </main>
    """
  end

  @doc "The form for a new event type."
  @spec new(map()) :: Phoenix.LiveView.Rendered.t()
  def new(assigns) do
    ~H"""
    <main>
      <Components.header heading={@heading} flash={@flash} />
      <.event_type_form changeset={@changeset} action="/admin/event_types" method="post" />
    </main>
    """
  end

  @doc "The form for a stored event type, filled in."
  @spec edit(map()) :: Phoenix.LiveView.Rendered.t()
  def edit(assigns) do
    ~H"""
    <main>
      <Components.header heading={@heading} flash={@flash} />
      <.event_type_form
        changeset={@changeset}
        action={"/admin/event_types/#{@changeset.data.id}"}
        method="patch"
      />
    </main>
    """
  end

  attr :changeset, Ecto.Changeset, required: true
  attr :action, :string, required: true
  attr :method, :string, required: true

  @doc "Form `#event-type-form`, fields `event_type[...]`, the reasons above it."
  @spec event_type_form(map()) :: Phoenix.LiveView.Rendered.t()
  def event_type_form(assigns) do
    assigns =
      assigns
      |> assign(:form, to_form(assigns.changeset, as: :event_type))
      |> assign(:labels, @labels)

    ~H"""
    <Components.errors changeset={@changeset} labels={@labels} />
    <.form for={@form} action={@action} method={@method} id="event-type-form">
      <p>
        <label for={@form[:name].id}>{@labels.name}</label>
        <input
          type="text"
          name={@form[:name].name}
          id={@form[:name].id}
          value={@form[:name].value}
          required
          autocomplete="off"
        />
      </p>
      <p>
        <label for={@form[:slug].id}>{@labels.slug}</label>
        <input
          type="text"
          name={@form[:slug].name}
          id={@form[:slug].id}
          value={@form[:slug].value}
          required
          pattern="[a-z0-9\-]+"
          autocomplete="off"
        />
      </p>
      <.number field={@form[:duration_min]} label={@labels.duration_min} min="5" max="480" />
      <.number field={@form[:buffer_before_min]} label={@labels.buffer_before_min} min="0" />
      <.number field={@form[:buffer_after_min]} label={@labels.buffer_after_min} min="0" />
      <.number field={@form[:min_notice_min]} label={@labels.min_notice_min} min="0" />
      <.number field={@form[:horizon_days]} label={@labels.horizon_days} min="1" />
      <p>
        <label for={@form[:questions_text].id}>{@labels.questions_text}</label>
        <textarea
          name={@form[:questions_text].name}
          id={@form[:questions_text].id}
          rows="4"
          autocomplete="off"
        >{@form[:questions_text].value}</textarea>
      </p>
      <p>
        <input type="hidden" name={@form[:active].name} value="false" />
        <input
          type="checkbox"
          name={@form[:active].name}
          id={@form[:active].id}
          value="true"
          checked={Phoenix.HTML.Form.normalize_value("checkbox", @form[:active].value)}
          autocomplete="off"
        />
        <label for={@form[:active].id}>{@labels.active}</label>
      </p>
      <button type="submit">Save</button>
    </.form>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :min, :string, required: true
  attr :max, :string, default: nil

  defp number(assigns) do
    ~H"""
    <p>
      <label for={@field.id}>{@label}</label>
      <input
        type="number"
        name={@field.name}
        id={@field.id}
        value={@field.value}
        required
        min={@min}
        max={@max}
        autocomplete="off"
      />
    </p>
    """
  end

  defp minutes(1), do: "1 minute"
  defp minutes(count), do: "#{count} minutes"

  defp state(true), do: "Active"
  defp state(false), do: "Inactive"
end
