defmodule Calendex.Availability.Values.QuestionTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Values.Question

  test "holds the answer key, the label and whether it is required" do
    question = %Question{key: "topic", label: "Topic", required: true}
    assert {question.key, question.label, question.required} == {"topic", "Topic", true}
  end

  test "needs every field" do
    assert_raise ArgumentError, fn -> struct!(Question, key: "topic") end
  end
end
