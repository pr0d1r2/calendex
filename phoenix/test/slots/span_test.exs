defmodule Calendex.Slots.SpanTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Weekly
  alias Calendex.Slots.Span

  @span %Span{from: 540, to: 600}

  test "reads \"HH:MM\" ranges as minutes of the day" do
    range = %Weekly{weekday: 1, start_time: "09:05", end_time: "23:59"}
    assert Span.of(range) == %Span{from: 545, to: 1439}
  end

  test "reaches a span it overlaps or touches, not a later one" do
    reached = Enum.map([580, 600, 601], &Span.reaches?(@span, %Span{from: &1, to: 700}))
    assert reached == [true, true, false]
  end

  test "joins to the further end" do
    assert Span.join(@span, %Span{from: 560, to: 570}) == @span
    assert Span.join(@span, %Span{from: 600, to: 660}) == %Span{from: 540, to: 660}
  end

  test "overlaps a range sharing a minute, not one touching its ends" do
    assert Span.overlaps?(@span, 599, 630)
    refute Span.overlaps?(@span, 600, 630)
    refute Span.overlaps?(@span, 500, 540)
  end

  test "places each grid start so the slot ends by its end" do
    assert Enum.map([25, 60, 61], &Span.grid(@span, &1)) == [[540, 565], [540], []]
  end
end
