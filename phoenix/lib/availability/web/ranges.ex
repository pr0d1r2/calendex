defmodule Calendex.Availability.Web.Ranges do
  @moduledoc """
  The actions both wall-clock range pages share (availability:T2), as
  Rails' RangesController: the list and an empty form, add one (303 back
  to the page, or the page again with 422 and `#errors`), delete one (303
  back). `RuleController` and `OverrideController` name the schema and
  the page path; each renders through its own HTML module. Ranges have
  no edit form: delete and add again.
  """
  import Phoenix.Controller
  import Plug.Conn

  alias Calendex.Availability
  alias Calendex.Availability.Web.Components
  alias Calendex.Repo

  @typedoc "A range page: its schema, path and heading."
  @type page :: %{schema: module(), path: String.t(), heading: String.t()}

  @doc "GET: the stored ranges and an empty form."
  @spec index(Plug.Conn.t(), page()) :: Plug.Conn.t()
  def index(conn, page), do: show(conn, page, page.schema.changeset(%{}))

  @doc "POST: adds a range from the form's fields."
  @spec create(Plug.Conn.t(), page(), map()) :: Plug.Conn.t()
  def create(conn, page, params) do
    params
    |> page.schema.changeset()
    |> Repo.insert()
    |> saved(conn, page)
  end

  @doc "DELETE /:id: removes a range; an unknown one is a 404."
  @spec delete(Plug.Conn.t(), page(), String.t()) :: Plug.Conn.t()
  def delete(conn, page, id) do
    page.schema
    |> Repo.get!(id)
    |> Repo.delete!()

    back(conn, page, "Deleted.")
  end

  defp saved({:ok, _range}, conn, page), do: back(conn, page, "Saved.")

  defp saved({:error, changeset}, conn, page) do
    conn
    |> put_status(:unprocessable_entity)
    |> show(page, changeset)
  end

  defp show(conn, page, changeset) do
    render(conn, :index,
      page_title: Components.title(page.heading),
      heading: page.heading,
      time_zone: Availability.time_zone(),
      ranges: page.schema.listed(),
      changeset: changeset
    )
  end

  defp back(conn, page, notice) do
    conn
    |> put_flash(:info, notice)
    |> put_status(:see_other)
    |> redirect(to: page.path)
  end
end
