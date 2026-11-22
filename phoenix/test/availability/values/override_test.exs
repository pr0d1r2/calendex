defmodule Calendex.Availability.Values.OverrideTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Override

  test "holds a local date, HH:MM ends and the kind" do
    override = %Override{
      date: ~D[2026-12-24],
      start_time: "12:00",
      end_time: "17:00",
      kind: :remove
    }

    assert {override.date, override.kind} == {~D[2026-12-24], :remove}
  end

  test "needs every field" do
    assert_raise ArgumentError, fn -> struct!(Override, kind: :add) end
  end
end
