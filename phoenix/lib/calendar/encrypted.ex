defmodule Calendex.Calendar.Encrypted do
  @moduledoc """
  An Ecto type that keeps a string encrypted at rest (.:V10): the column
  holds `Plug.Crypto.MessageEncryptor` ciphertext (XChaCha20-Poly1305,
  authenticated), the struct holds the plain string. The key derives from
  the endpoint's `secret_key_base`, which production sets from
  `CALENDEX_SECRET_KEY` (config/runtime.exs): Phoenix's own encrypted
  cookie mechanism, as Rails' Active Record Encryption derives from
  `secret_key_base`.
  """
  use Ecto.Type

  alias Plug.Crypto.KeyGenerator
  alias Plug.Crypto.MessageEncryptor

  @salt "calendar/refresh_token"
  @aad "calendar_credentials.refresh_token"

  @impl Ecto.Type
  @spec type() :: :string
  def type, do: :string

  @impl Ecto.Type
  @spec cast(term()) :: {:ok, String.t()} | :error
  def cast(value) when is_binary(value), do: {:ok, value}
  def cast(_value), do: :error

  @impl Ecto.Type
  @spec dump(term()) :: {:ok, String.t()} | :error
  def dump(value) when is_binary(value),
    do: {:ok, MessageEncryptor.encrypt(value, @aad, key(), "")}

  def dump(_value), do: :error

  @impl Ecto.Type
  @spec load(term()) :: {:ok, String.t()} | :error
  def load(ciphertext) when is_binary(ciphertext) do
    MessageEncryptor.decrypt(ciphertext, @aad, key(), "")
  end

  def load(_ciphertext), do: :error

  defp key do
    :secret_key_base
    |> CalendexWeb.Endpoint.config()
    |> KeyGenerator.generate(@salt, length: 32, cache: Plug.Crypto.Keys)
  end
end
