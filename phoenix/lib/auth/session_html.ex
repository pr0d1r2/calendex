defmodule Calendex.Auth.SessionHTML do
  @moduledoc "The `/login` page (root §I): ids `login-form` and `email`, as in every build (.:V1)."
  use CalendexWeb, :html

  @doc "The email form, with an optional notice above it."
  @spec new(map()) :: Phoenix.LiveView.Rendered.t()
  def new(assigns) do
    ~H"""
    <main>
      <h1>Sign in</h1>
      <p :if={@notice} id="login-notice">{@notice}</p>
      <.form for={%{}} action="/login" id="login-form">
        <label for="email">Email</label>
        <input type="email" name="email" id="email" required autocomplete="email" />
        <button type="submit">Email me a sign-in link</button>
      </.form>
    </main>
    """
  end
end
