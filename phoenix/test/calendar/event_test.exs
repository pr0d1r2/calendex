defmodule Calendex.Calendar.EventTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Event
  alias Calendex.Calendar.Google

  test "takes the id and Meet link of an events resource (.:V6)" do
    json = Google.json("event")
    assert Event.from(json) == Google.event()
  end

  test "has no Meet link when Google made none" do
    assert Event.from(%{"id" => "e"}) == %Event{id: "e", meet_url: nil}
  end

  test "is empty for an answer that is not an object" do
    assert Event.from([]) == %Event{id: nil, meet_url: nil}
  end
end
