defmodule CalendexWeb.ErrorHTML do
  @moduledoc "Plain status text for an HTML request that fails (config :render_errors)."
  use CalendexWeb, :html

  @doc ~s(The template's status text: "404.html" renders as "Not Found".)
  @spec render(String.t(), map()) :: String.t()
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
