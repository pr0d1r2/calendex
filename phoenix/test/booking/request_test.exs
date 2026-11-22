defmodule Calendex.Booking.RequestTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Question
  alias Calendex.Booking.Request

  @params %{
    "start_at" => "2026-12-07T08:00:00Z",
    "tz" => "Europe/Warsaw",
    "name" => " Ada ",
    "email" => "ada@example.com"
  }

  @topic %Question{key: "topic", label: "Topic", required: true}
  @notes %Question{key: "notes", label: "Notes", required: false}

  defp check(changes, questions \\ []) do
    @params
    |> Map.merge(changes)
    |> Request.new()
    |> Request.check(questions)
  end

  test "reads blank for anything not a string" do
    request = Request.new(%{"name" => %{"x" => "y"}, "answers" => "nope"})
    assert {request.name, request.answers, request.start_at} == {"", %{}, ""}
  end

  test "books the UTC start and the trimmed fields" do
    assert {:ok, %{start_at: ~U[2026-12-07 08:00:00Z], fields: fields}} = check(%{})
    assert fields == %{name: "Ada", email: "ada@example.com", tz: "Europe/Warsaw", answers: %{}}
  end

  test "reads any offset as UTC" do
    assert {:ok, %{start_at: ~U[2026-12-07 08:00:00Z]}} =
             check(%{"start_at" => "2026-12-07T09:00:00+01:00"})
  end

  test "keeps answers only for the questions' keys, trimmed, blank ones dropped" do
    answers = %{"topic" => " Plans ", "notes" => "  ", "other" => "x"}
    assert {:ok, %{fields: %{answers: kept}}} = check(%{"answers" => answers}, [@topic, @notes])
    assert kept == %{"topic" => "Plans"}
  end

  test "names every reason, in Rails' order" do
    assert check(
             %{"name" => " ", "email" => "nope", "start_at" => "soon", "tz" => "Mars/Olympus"},
             [
               @topic
             ]
           ) ==
             {:error,
              [
                "Name can't be blank",
                "Email is invalid",
                "Start time is invalid",
                "Zone is invalid",
                "Topic needs an answer"
              ]}
  end

  test "refuses names and emails over 255 characters" do
    long = String.duplicate("a", 250)

    assert check(%{"name" => long <> "aaaaaa", "email" => long <> "@example.com"}) ==
             {:error,
              [
                "Name is too long (maximum is 255 characters)",
                "Email is too long (maximum is 255 characters)"
              ]}
  end

  test "start_time/1 reads ISO 8601 with an offset, keeps a fraction, else nil" do
    assert Request.start_time("2026-12-07T08:00:00.000Z") == ~U[2026-12-07 08:00:00Z]
    assert Request.start_time("2026-12-07T08:00:00.5Z") == ~U[2026-12-07 08:00:00.5Z]
    assert Request.start_time("2026-12-07T08:00:00") == nil
    assert Request.start_time(nil) == nil
  end

  test "zone/1 is the tz when it names a zone" do
    utc = Request.new(%{"tz" => "UTC"})
    assert Request.zone(utc) == "UTC"
    blank = Request.new(%{})
    assert Request.zone(blank) == nil
  end
end
