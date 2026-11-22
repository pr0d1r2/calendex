defmodule CalendexWeb.Router do
  @moduledoc """
  Every path of root §I. Each node's routes, and the browser pipeline they
  pipe through (session, CSRF, root layout), join here with the wave that
  builds the node.
  """
  use CalendexWeb, :router

  # Bench readiness (root §I): no session, no CSRF, no layout.
  get "/up", CalendexWeb.UpController, :show
end
