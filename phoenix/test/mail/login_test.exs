defmodule Calendex.Mail.LoginTest do
  use ExUnit.Case, async: true

  alias Calendex.Mail.Login

  test "holds the recipient and the magic link" do
    login = %Login{email: "owner@example.com", url: "http://localhost:3101/login/t"}

    assert Map.from_struct(login) == %{
             email: "owner@example.com",
             url: "http://localhost:3101/login/t"
           }
  end
end
