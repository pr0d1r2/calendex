defmodule Calendex.Slots.Cases do
  @moduledoc """
  The shared slot cases (slots V3): `fixtures/slots/*.json`, which every
  build runs unchanged. Each case holds the inputs of
  `Calendex.Slots.compute/1` as JSON and the expected slot starts as
  ISO 8601 UTC strings.
  """

  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Override
  alias Calendex.Availability.Values.Schedule
  alias Calendex.Availability.Values.Weekly
  alias Calendex.Slots.Query

  @fixtures Path.expand("../../../fixtures/slots", __DIR__)

  @doc "Every case of `fixtures/slots/<name>.json`, as decoded JSON."
  @spec cases(String.t()) :: [map()]
  def cases(name) do
    @fixtures
    |> Path.join("#{name}.json")
    |> File.read!()
    |> Jason.decode!()
    |> Map.fetch!("cases")
  end

  @doc "The `Query` of a case."
  @spec query(map()) :: Query.t()
  def query(%{"range" => %{"first" => first, "last" => last}} = json) do
    first = Date.from_iso8601!(first)
    last = Date.from_iso8601!(last)

    %Query{
      offering: offering(json["event_type"]),
      schedule: schedule(json),
      busy: Enum.map(json["busy"], &{time(&1["start"]), time(&1["end"])}),
      now: time(json["now"]),
      range: Date.range(first, last, 1),
      tz: json["tz"]
    }
  end

  @doc "An `Offering` with the minutes and days of a case's `event_type`."
  @spec offering(map()) :: Offering.t()
  def offering(minutes) do
    %Offering{
      id: 1,
      slug: "intro-30",
      name: "Intro",
      questions: [],
      duration_min: minutes["duration_min"],
      buffer_before_min: minutes["buffer_before_min"],
      buffer_after_min: minutes["buffer_after_min"],
      min_notice_min: minutes["min_notice_min"],
      horizon_days: minutes["horizon_days"]
    }
  end

  @doc "Slot starts as the ISO 8601 UTC strings the cases expect."
  @spec iso([DateTime.t()]) :: [String.t()]
  def iso(starts), do: Enum.map(starts, &DateTime.to_iso8601/1)

  defp schedule(json) do
    %Schedule{
      time_zone: json["time_zone"],
      weekly: Enum.map(json["weekly"], &weekly/1),
      overrides: Enum.map(json["overrides"], &override/1)
    }
  end

  defp weekly(range) do
    %Weekly{
      weekday: range["weekday"],
      start_time: range["start_time"],
      end_time: range["end_time"]
    }
  end

  defp override(range) do
    %Override{
      date: Date.from_iso8601!(range["date"]),
      kind: kind(range["kind"]),
      start_time: range["start_time"],
      end_time: range["end_time"]
    }
  end

  defp kind("add"), do: :add
  defp kind("remove"), do: :remove

  defp time(iso) do
    {:ok, time, 0} = DateTime.from_iso8601(iso)
    time
  end
end
