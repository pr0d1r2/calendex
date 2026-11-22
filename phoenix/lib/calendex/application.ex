defmodule Calendex.Application do
  @moduledoc """
  Starts the Repo, Oban on the same database (phoenix C4), PubSub for
  LiveView, and the endpoint on 3102 (phoenix C7); first it attaches the
  reminder node to booking's change events (reminder §I), as the Rails
  reminder pack's initializer does, and starts the calendar node's HTTP
  client profile (calendar:V4).
  """
  use Boundary,
    top_level?: true,
    deps: [Calendex.Calendar, Calendex.Reminder, Calendex, CalendexWeb]

  use Application

  @impl Application
  def start(_type, _args) do
    :ok = Calendex.Reminder.follow()
    :ok = Calendex.Calendar.start_client()

    children = [
      Calendex.Repo,
      {Oban, Application.fetch_env!(:calendex, Oban)},
      {Phoenix.PubSub, name: Calendex.PubSub},
      CalendexWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Calendex.Supervisor)
  end

  @impl Application
  def config_change(changed, _new, removed) do
    CalendexWeb.Endpoint.config_change(changed, removed)
  end
end
