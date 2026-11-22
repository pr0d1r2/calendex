defmodule Calendex.SlotsTest do
  # The slots node's public API (slots §I fn) against the shared cases
  # (slots V1, V3): fixtures/slots/basic.json for .:V3, dst.json for the
  # Europe/Warsaw spring-forward and fall-back of .:V4 (slots V2).
  use ExUnit.Case, async: true

  alias Calendex.HubGraph
  alias Calendex.Slots
  alias Calendex.Slots.Cases

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Slots) == HubGraph.hub_deps("slots")
  end

  test "exports the query, not the computation" do
    opts = HubGraph.boundary_opts(Calendex.Slots)
    assert Keyword.fetch!(opts, :exports) == [Query]
  end

  for file <- ~w[basic dst] do
    describe "fixtures/slots/#{file}.json" do
      for json <- Cases.cases(file) do
        @json json
        test @json["name"] do
          starts =
            @json
            |> Cases.query()
            |> Slots.compute()

          assert Cases.iso(starts) == @json["expected"]
        end
      end
    end
  end

  test "answers UTC DateTimes" do
    starts =
      "basic"
      |> Cases.cases()
      |> hd()
      |> Cases.query()
      |> Slots.compute()

    assert starts != []
    assert Enum.all?(starts, &(&1.time_zone == "Etc/UTC"))
  end
end
