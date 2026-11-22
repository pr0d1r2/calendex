defmodule Calendex.Calendar.Factory do
  @moduledoc "The calendar node's records, as the Rails factory builds them (ExMachina)."
  use ExMachina.Ecto, repo: Calendex.Repo

  alias Calendex.Calendar.Credential

  @doc "A connected credential: the token fixture's tokens, an hour to live."
  @spec calendar_credential_factory() :: Credential.t()
  def calendar_credential_factory do
    %Credential{
      refresh_token: "1//fake-refresh-token",
      access_token: "ya29.fake-access-token",
      expires_at: DateTime.add(DateTime.utc_now(), 1, :hour)
    }
  end
end
