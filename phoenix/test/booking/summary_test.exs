defmodule Calendex.Booking.SummaryTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Record
  alias Calendex.Booking.Summary

  @record %Record{
    id: 7,
    event_type_id: 3,
    start_at: ~U[2026-12-07 08:00:00Z],
    end_at: ~U[2026-12-07 08:30:00Z],
    name: "Ada",
    email: "ada@example.com",
    tz: "Europe/Warsaw",
    created_at: ~U[2026-11-30 08:00:00.000000Z],
    token_sha256: "secret"
  }

  test "keeps the summary fields of a row, nothing else" do
    summary = Summary.from(@record)
    assert %Summary{id: 7, event_type_id: 3, name: "Ada", cancelled_at: nil} = summary
    refute Map.has_key?(summary, :token_sha256)
  end

  test "is active until cancelled" do
    active = Summary.from(@record)
    assert Summary.active?(active)
    cancelled = Summary.from(%{@record | cancelled_at: ~U[2026-12-01 00:00:00Z]})
    refute Summary.active?(cancelled)
  end
end
