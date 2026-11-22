defmodule CalendexWeb.Layouts do
  @moduledoc """
  The root layout every HTML page renders in. Templates stay in `~H` inside
  their module, so line coverage and the mirror test reach them.
  """
  use CalendexWeb, :html

  @doc "The HTML document around every page."
  @spec root(map()) :: Phoenix.LiveView.Rendered.t()
  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={get_csrf_token()} />
        <.live_title default="calendex">{assigns[:page_title]}</.live_title>
        <link phx-track-static rel="stylesheet" href={~p"/assets/app.css"} />
        <script defer phx-track-static src="/vendor/phoenix.min.js">
        </script>
        <script defer phx-track-static src="/vendor/phoenix_live_view.min.js">
        </script>
        <script defer phx-track-static src={~p"/assets/app.js"}>
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
