defmodule Calendex.Auth.Components do
  @moduledoc "Auth's pieces of other nodes' pages: the sign-out form every admin page carries (root §I)."
  use CalendexWeb, :html

  @doc "POST /logout with the CSRF token, as form `logout-form`: the id every build shares (.:V1)."
  @spec logout_form(map()) :: Phoenix.LiveView.Rendered.t()
  def logout_form(assigns) do
    ~H"""
    <.form for={%{}} action="/logout" id="logout-form">
      <button type="submit">Sign out</button>
    </.form>
    """
  end
end
