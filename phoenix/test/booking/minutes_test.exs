defmodule Calendex.Booking.MinutesTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Minutes

  test "is an interval column" do
    assert Minutes.type() == :interval
  end

  test "casts whole minutes, nothing else" do
    assert Minutes.cast(15) == {:ok, 15}
    assert Minutes.cast(-1) == :error
    assert Minutes.cast("15") == :error
  end

  test "dumps minutes as an interval of seconds" do
    assert Minutes.dump(15) == {:ok, %Postgrex.Interval{secs: 900}}
    assert Minutes.dump(nil) == :error
  end

  test "loads an interval of days and seconds as minutes" do
    assert Minutes.load(%Postgrex.Interval{secs: 900}) == {:ok, 15}
    assert Minutes.load(%Postgrex.Interval{days: 1, secs: 60}) == {:ok, 1441}
    assert Minutes.load(%Postgrex.Interval{months: 1}) == :error
  end
end
