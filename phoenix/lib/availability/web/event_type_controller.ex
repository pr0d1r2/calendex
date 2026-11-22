defmodule Calendex.Availability.Web.EventTypeController do
  @moduledoc """
  `/admin/event_types` CRUD (root §I, availability:T1, availability:V1),
  owner only (.:V11). A refused save renders its form again with 422; a
  request without the `event_type` fields is a 400 (no clause matches).
  """
  use CalendexWeb, :controller

  alias Calendex.Availability.EventType
  alias Calendex.Availability.Web.Components
  alias Calendex.Repo

  plug Calendex.Auth.RequireOwner

  @list "/admin/event_types"

  @doc "GET /admin/event_types: every event type, active or not."
  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    render(conn, :index,
      page_title: Components.title("Event types"),
      event_types: EventType.all()
    )
  end

  @doc "GET /admin/event_types/new"
  @spec new(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def new(conn, _params), do: form(conn, :new, Ecto.Changeset.change(%EventType{}))

  @doc "GET /admin/event_types/:id/edit"
  @spec edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def edit(conn, %{"id" => id}) do
    changeset =
      id
      |> find()
      |> Ecto.Changeset.change()

    form(conn, :edit, changeset)
  end

  @doc "POST /admin/event_types"
  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{"event_type" => params}) when is_map(params) do
    %EventType{}
    |> EventType.changeset(params)
    |> Repo.insert()
    |> saved(conn, :new)
  end

  @doc "PATCH /admin/event_types/:id"
  @spec update(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def update(conn, %{"id" => id, "event_type" => params}) when is_map(params) do
    id
    |> find()
    |> EventType.changeset(params)
    |> Repo.update()
    |> saved(conn, :edit)
  end

  @doc "DELETE /admin/event_types/:id"
  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, %{"id" => id}) do
    id
    |> find()
    |> Repo.delete!()

    back(conn, "Event type deleted.")
  end

  defp find(id) do
    EventType
    |> Repo.get!(id)
    |> EventType.with_text()
  end

  defp saved({:ok, _event_type}, conn, _form), do: back(conn, "Event type saved.")

  defp saved({:error, changeset}, conn, form) do
    conn
    |> put_status(:unprocessable_entity)
    |> form(form, changeset)
  end

  defp form(conn, page, changeset) do
    heading = heading(page, changeset.data)

    render(conn, page,
      page_title: Components.title(heading),
      heading: heading,
      changeset: changeset
    )
  end

  # The stored name, not the one a refused edit typed (Rails' name_was).
  defp heading(:new, _event_type), do: "New event type"
  defp heading(:edit, event_type), do: "Edit #{event_type.name}"

  defp back(conn, notice) do
    conn
    |> put_flash(:info, notice)
    |> put_status(:see_other)
    |> redirect(to: @list)
  end
end
