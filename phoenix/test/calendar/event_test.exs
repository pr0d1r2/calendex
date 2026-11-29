defmodule Calendex.Calendar.EventTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Event
  alias Calendex.Calendar.Google

  test "takes the id and Meet link of an events resource (.:V6)" do
    json = Google.json("event")
    assert Event.from(json) == {:ok, Google.event()}
  end

  test "has no Meet link when Google made none" do
    assert Event.from(%{"id" => "e"}) == {:ok, %Event{id: "e", meet_url: nil}}
  end

  # A malformed reply is a calendar error, retried like any (.:V6).
  test "is an error for an answer without an id, or not an object" do
    for json <- [%{}, %{"id" => ""}, %{"id" => 7}, []] do
      assert Event.from(json) == {:error, %Error{message: "Google answered no event"}}
    end
  end
end
