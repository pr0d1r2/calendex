defmodule Calendex.Mail.Login do
  @moduledoc """
  A magic link as mail sees it (mail §I): auth builds the absolute
  `/login/:token` url and decides the email is the owner's (.:V9).
  """

  @enforce_keys [:email, :url]
  defstruct @enforce_keys

  @type t :: %__MODULE__{email: String.t(), url: String.t()}
end
