defmodule Calendex.Calendar.InviteTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Invite

  test "requires every field a calendar event needs" do
    assert_raise ArgumentError, fn -> struct!(Invite, id: 1) end
  end
end
