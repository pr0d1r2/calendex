defmodule Calendex.Slots.QueryTest do
  use ExUnit.Case, async: true

  alias Calendex.Slots.Query

  test "holds the inputs of compute (slots §I fn)" do
    struct = Query.__struct__()
    fields = Map.keys(struct)
    assert Enum.sort(fields) == [:__struct__, :busy, :now, :offering, :range, :schedule, :tz]
  end
end
