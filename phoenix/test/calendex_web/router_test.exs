defmodule CalendexWeb.RouterTest do
  use ExUnit.Case, async: true

  alias Calendex.Auth.SessionController
  alias Calendex.Availability.Web.EventTypeController
  alias Calendex.Availability.Web.OverrideController
  alias Calendex.Availability.Web.RuleController
  alias CalendexWeb.Router

  defp route(verb, path), do: Phoenix.Router.route_info(Router, verb, path, "localhost")

  test "routes GET /up to the readiness check (root §I)" do
    assert %{plug: CalendexWeb.UpController, plug_opts: :show} = route("GET", "/up")
  end

  test "routes /login and /logout to the auth node (root §I, auth §I)" do
    assert %{plug: SessionController, plug_opts: :new} = route("GET", "/login")
    assert %{plug: SessionController, plug_opts: :create} = route("POST", "/login")
    assert %{plug: SessionController, plug_opts: :show} = route("GET", "/login/t0k3n")
    assert %{plug: SessionController, plug_opts: :delete} = route("POST", "/logout")
  end

  test "sends the auth routes through the browser pipeline (session, CSRF)" do
    assert %{pipe_through: [:browser]} = route("POST", "/logout")
  end

  test "routes /admin/event_types CRUD to the availability node (root §I, availability README)" do
    assert %{plug: EventTypeController, plug_opts: :index} = route("GET", "/admin/event_types")
    assert %{plug: EventTypeController, plug_opts: :new} = route("GET", "/admin/event_types/new")
    assert %{plug: EventTypeController, plug_opts: :create} = route("POST", "/admin/event_types")

    assert %{plug: EventTypeController, plug_opts: :edit} =
             route("GET", "/admin/event_types/1/edit")

    assert %{plug: EventTypeController, plug_opts: :update} =
             route("PATCH", "/admin/event_types/1")

    assert %{plug: EventTypeController, plug_opts: :delete} =
             route("DELETE", "/admin/event_types/1")
  end

  test "serves no event type show page" do
    assert :error = route("GET", "/admin/event_types/1")
  end

  test "routes the weekly ranges and the overrides: list, add, delete" do
    assert %{plug: RuleController, plug_opts: :index} = route("GET", "/admin/availability")
    assert %{plug: RuleController, plug_opts: :create} = route("POST", "/admin/availability")
    assert %{plug: RuleController, plug_opts: :delete} = route("DELETE", "/admin/availability/1")
    assert %{plug: OverrideController, plug_opts: :index} = route("GET", "/admin/overrides")
    assert %{plug: OverrideController, plug_opts: :create} = route("POST", "/admin/overrides")
    assert %{plug: OverrideController, plug_opts: :delete} = route("DELETE", "/admin/overrides/1")
  end

  test "sends the availability routes through the browser pipeline (session, CSRF)" do
    assert %{pipe_through: [:browser]} = route("POST", "/admin/availability")
  end
end
