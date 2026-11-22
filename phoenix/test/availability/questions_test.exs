defmodule Calendex.Availability.QuestionsTest do
  use ExUnit.Case, async: true

  alias Calendex.Availability.Questions

  @company %{"key" => "company", "label" => "Company", "required" => false}
  @topic %{"key" => "what_to_discuss", "label" => "What to discuss?", "required" => true}

  defp company_with(field), do: Map.merge(@company, field)

  describe "parse/1" do
    test "reads one question per line, a trailing * marking it required" do
      assert Questions.parse("Company\nWhat to discuss? *\n") == [@company, @topic]
    end

    test "skips blank lines and surrounding spaces" do
      assert Questions.parse("\n  Company  \r\n\n") == [@company]
    end

    test "reads nothing from nil" do
      assert Questions.parse(nil) == []
    end

    test "takes one trailing * as the required mark, as Ruby's delete_suffix" do
      assert [%{"label" => "Topic *", "required" => true}] = Questions.parse("Topic **")
    end
  end

  describe "key/1 (availability README)" do
    test "lowercases and turns every run of other characters into _" do
      assert Questions.key("What to discuss?") == "what_to_discuss"
    end

    test "turns - into _, as the reading says" do
      assert Questions.key("Follow-up call") == "follow_up_call"
    end

    test "transliterates to ASCII as Rails' parameterize does" do
      assert Questions.key("Zażółć gęślą jaźń Straße æ") == "zazolc_gesla_jazn_strasse_ae"
    end

    test "trims _ at both ends" do
      assert Questions.key("  (Company) ") == "company"
    end

    test "leaves no key for a label of other characters only" do
      assert Questions.key("??") == ""
    end
  end

  # The shared cases (availability T3), as Rails computes them.
  describe "key/1 with fixtures/questions/keys.json" do
    for %{"label" => label, "key" => key} <-
          "../../../fixtures/questions/keys.json"
          |> Path.expand(__DIR__)
          |> File.read!()
          |> Jason.decode!() do
      test "reads #{inspect(label)} as #{inspect(key)}" do
        assert Questions.key(unquote(label)) == unquote(key)
      end
    end
  end

  describe "text/1" do
    test "writes what parse reads" do
      assert Questions.text([@company, @topic]) == "Company\nWhat to discuss? *"
    end
  end

  describe "valid?/1" do
    test "accepts well-formed questions" do
      assert Questions.valid?([@company, @topic])
    end

    test "accepts none" do
      assert Questions.valid?([])
    end

    test "refuses what is not a list" do
      refute Questions.valid?(@company)
    end

    test "refuses an item that is not a question" do
      refute Questions.valid?(["Company"])
    end

    test "refuses a key outside [a-z0-9_]" do
      refute Questions.valid?([company_with(%{"key" => "Com pany"})])
    end

    test "refuses a label that leaves no key" do
      questions = Questions.parse("?? *")
      refute Questions.valid?(questions)
    end

    test "refuses a blank label" do
      refute Questions.valid?([company_with(%{"label" => " "})])
    end

    test "refuses a label that is not text" do
      refute Questions.valid?([company_with(%{"label" => 1})])
    end

    test "refuses a required flag that is not a boolean" do
      refute Questions.valid?([company_with(%{"required" => "yes"})])
    end

    test "refuses another field" do
      refute Questions.valid?([company_with(%{"type" => "text"})])
    end

    test "refuses two questions with one key" do
      questions = Questions.parse("Company\ncompany *")
      refute Questions.valid?(questions)
    end
  end
end
