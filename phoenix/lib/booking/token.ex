defmodule Calendex.Booking.Token do
  @moduledoc """
  The booker's token (.:V9): 256 random bits, of which the bookings table
  keeps only the hex SHA-256. The raw token lives in the 303 Location and
  the booker's mail. A mail job carries it sealed (encrypted and signed
  with `Plug.Crypto`, key derived from the endpoint's `secret_key_base`,
  which production derives from `CALENDEX_SECRET_KEY`), never in the clear.
  """

  @salt "booking/token"

  @doc "A fresh raw token: urlsafe base64 of 32 random bytes, 43 characters."
  @spec generate() :: String.t()
  def generate do
    32
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  @doc "The hex SHA-256 the table stores for a token."
  @spec digest(String.t()) :: String.t()
  def digest(token) do
    :sha256
    |> :crypto.hash(token)
    |> Base.encode16(case: :lower)
  end

  @doc "The token sealed for a job argument."
  @spec seal(String.t()) :: String.t()
  def seal(token), do: Plug.Crypto.encrypt(secret(), @salt, token)

  @doc "The token of a sealed value, or nil for nil or anything forged."
  @spec unseal(term()) :: String.t() | nil
  def unseal(sealed) when is_binary(sealed) do
    case Plug.Crypto.decrypt(secret(), @salt, sealed, max_age: :infinity) do
      {:ok, token} when is_binary(token) -> token
      _forged -> nil
    end
  end

  def unseal(_sealed), do: nil

  defp secret, do: CalendexWeb.Endpoint.config(:secret_key_base)
end
