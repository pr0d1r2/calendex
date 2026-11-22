defmodule Calendex.Mail.SmtpSettings do
  @moduledoc """
  Swoosh SMTP adapter settings from root §I `SMTP_URL`
  (`smtp://[user[:password]@]host[:port]`), Mailpit by default (.:C7).
  """

  @doc "Relay, port and credentials, each only when the URL names it."
  @spec parse(String.t()) :: keyword()
  def parse(url) do
    uri = URI.parse(url)

    [relay: uri.host, port: uri.port]
    |> Kernel.++(credentials(uri.userinfo))
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp credentials(nil), do: []

  defp credentials(userinfo) do
    case String.split(userinfo, ":", parts: 2) do
      [user, password] -> [username: URI.decode(user), password: URI.decode(password)]
      [user] -> [username: URI.decode(user)]
    end
  end
end
