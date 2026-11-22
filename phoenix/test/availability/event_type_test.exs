defmodule Calendex.Availability.EventTypeTest do
  use Calendex.DataCase, async: true

  import Calendex.Availability.Factory

  alias Calendex.Availability.EventType
  alias Calendex.Availability.Questions
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Question

  @valid %{"name" => "Intro call", "slug" => "intro-30", "duration_min" => "30"}

  defp changeset(params), do: EventType.changeset(%EventType{}, Map.merge(@valid, params))

  defp errors(params) do
    params
    |> changeset()
    |> errors_on()
  end

  test "defaults to no buffers, no notice, 60 days, no questions, active" do
    assert %EventType{
             buffer_before_min: 0,
             buffer_after_min: 0,
             min_notice_min: 0,
             horizon_days: 60,
             questions: [],
             active: true
           } = %EventType{}
  end

  test "takes the database defaults the same" do
    {:ok, stored} =
      %{}
      |> changeset()
      |> Repo.insert()

    assert %{horizon_days: 60, questions: [], active: true} = Repo.reload!(stored)
  end

  describe "slug (availability:V1)" do
    test "accepts [a-z0-9-]+" do
      for slug <- ["intro-30", "a", "2026"], do: assert(changeset(%{"slug" => slug}).valid?)
    end

    test "refuses anything outside [a-z0-9-]" do
      for slug <- ["Intro", "intro_30", "intro/30", "intró"] do
        assert errors(%{"slug" => slug}).slug == ["has invalid format"]
      end
    end

    test "refuses a trailing newline" do
      refute changeset(%{"slug" => "intro\n"}).valid?
    end

    test "refuses every first path segment the app serves" do
      for slug <- EventType.reserved_slugs() do
        assert errors(%{"slug" => slug}).slug == ["is reserved"]
      end
    end

    test "names the segments of the reading" do
      assert EventType.reserved_slugs() == ~w(admin assets b login logout oauth rails up)
    end

    test "is required" do
      assert errors(%{"slug" => ""}).slug == ["can't be blank"]
    end

    test "is unique" do
      insert(:event_type, slug: "intro-30")
      assert errors(%{}).slug == ["has already been taken"]
    end

    test "is unique in the database too, raced or not" do
      insert(:event_type, slug: "intro-30")
      changeset = changeset(%{})
      assert {:error, refused} = Repo.insert(%{changeset | errors: [], valid?: true})
      assert errors_on(refused).slug == ["has already been taken"]
    end

    test "is refused by the database outside [a-z0-9-] too" do
      assert_raise Ecto.ConstraintError, ~r/event_types_slug_format/, fn ->
        Repo.insert!(%EventType{slug: "Intro", name: "x", duration_min: 30})
      end
    end
  end

  describe "numbers (availability:V1)" do
    test "takes a duration of 5..480 minutes" do
      assert changeset(%{"duration_min" => "5"}).valid?
      assert changeset(%{"duration_min" => "480"}).valid?

      assert errors(%{"duration_min" => "4"}).duration_min == [
               "must be greater than or equal to 5"
             ]

      assert errors(%{"duration_min" => "481"}).duration_min == [
               "must be less than or equal to 480"
             ]
    end

    test "refuses a duration that is not a whole number" do
      assert errors(%{"duration_min" => "30.5"}).duration_min == ["is invalid"]
    end

    test "refuses negative buffers and notice" do
      for field <- ["buffer_before_min", "buffer_after_min", "min_notice_min"] do
        refused = errors(%{field => "-1"})
        assert Map.has_key?(refused, String.to_existing_atom(field))
        assert changeset(%{field => "0"}).valid?
      end
    end

    test "takes a horizon of one day or more" do
      assert errors(%{"horizon_days" => "0"}).horizon_days == [
               "must be greater than or equal to 1"
             ]

      assert changeset(%{"horizon_days" => "1"}).valid?
    end

    test "refuses a blank one rather than taking the column default, as Rails" do
      assert errors(%{"buffer_before_min" => ""}).buffer_before_min == ["is invalid"]
      assert errors(%{"horizon_days" => ""}).horizon_days == ["is invalid"]
    end

    test "requires each one" do
      assert errors(%{"duration_min" => nil}).duration_min == ["can't be blank"]
    end

    test "is refused by the database outside 5..480 too" do
      assert_raise Ecto.ConstraintError, ~r/event_types_duration_range/, fn ->
        Repo.insert!(%EventType{slug: "intro", name: "x", duration_min: 481})
      end
    end
  end

  test "requires a name" do
    assert errors(%{"name" => " "}).name == ["can't be blank"]
  end

  test "requires active to be true or false" do
    assert errors(%{"active" => ""}).active == ["is invalid"]
    assert errors(%{"active" => nil}).active == ["can't be blank"]
    assert changeset(%{"active" => "0"}).changes.active == false
  end

  describe "questions" do
    test "are set from the admin form's text" do
      changeset = changeset(%{"questions_text" => "Company\nTopic *"})

      assert get_change(changeset, :questions) == [
               %{"key" => "company", "label" => "Company", "required" => false},
               %{"key" => "topic", "label" => "Topic", "required" => true}
             ]
    end

    test "are cleared by an empty text" do
      event_type =
        insert(:event_type, questions: [%{"key" => "a", "label" => "A", "required" => false}])

      changeset =
        event_type
        |> EventType.with_text()
        |> EventType.changeset(%{"questions_text" => ""})

      assert get_change(changeset, :questions) == []
    end

    test "stay as stored when no text is sent" do
      questions = [%{"key" => "a", "label" => "A", "required" => false}]
      event_type = insert(:event_type, questions: questions)
      assert get_field(EventType.changeset(event_type, %{}), :questions) == questions
    end

    test "refuses a label that leaves no key, or two labels with one key" do
      assert errors(%{"questions_text" => "??"}).questions == ["is invalid"]
      assert errors(%{"questions_text" => "Company\ncompany *"}).questions == ["is invalid"]
    end

    test "refuses a malformed stored list" do
      changeset = EventType.changeset(%EventType{questions: [%{"key" => "x"}]}, @valid)
      assert errors_on(changeset).questions == ["is invalid"]
    end

    test "are stored as jsonb and read back alike" do
      {:ok, stored} =
        %{"questions_text" => "Topic *"}
        |> changeset()
        |> Repo.insert()

      assert Repo.reload!(stored).questions == [
               %{"key" => "topic", "label" => "Topic", "required" => true}
             ]
    end

    test "read back as the admin form's text" do
      event_type = insert(:event_type, questions: Questions.parse("A\nB *"))
      assert EventType.with_text(event_type).questions_text == "A\nB *"
    end
  end

  describe "all/0" do
    test "lists every event type, inactive too, by name" do
      zoom = insert(:event_type, name: "Zoom chat")
      intro = insert(:event_type, name: "Intro")
      hidden = insert(:event_type, name: "Hidden", active: false)
      assert Enum.map(EventType.all(), & &1.id) == [hidden.id, intro.id, zoom.id]
    end
  end

  describe "offerings/0, offering/1, offering_by_id/1" do
    test "list only active ones, by name" do
      insert(:event_type, name: "Zoom chat", slug: "zoom")
      insert(:event_type, name: "Intro", slug: "intro-30")
      insert(:event_type, active: false)
      assert Enum.map(EventType.offerings(), & &1.slug) == ["intro-30", "zoom"]
    end

    test "find an active one by slug, not an inactive one" do
      insert(:event_type, slug: "intro-30")
      insert(:event_type, slug: "hidden", active: false)
      assert %Offering{slug: "intro-30"} = EventType.offering("intro-30")
      assert EventType.offering("hidden") == nil
    end

    test "find any by id, inactive too" do
      hidden = insert(:event_type, active: false)
      assert %Offering{id: id} = EventType.offering_by_id(hidden.id)
      assert id == hidden.id
      assert EventType.offering_by_id(0) == nil
    end
  end

  describe "to_offering/1" do
    test "carries the booker-side fields, the id and the questions as values" do
      event_type =
        insert(:event_type,
          slug: "intro-30",
          questions: [%{"key" => "topic", "label" => "Topic", "required" => true}]
        )

      assert EventType.to_offering(event_type) == %Offering{
               id: event_type.id,
               slug: "intro-30",
               name: "Intro call",
               duration_min: 30,
               buffer_before_min: 0,
               buffer_after_min: 0,
               min_notice_min: 0,
               horizon_days: 60,
               questions: [%Question{key: "topic", label: "Topic", required: true}]
             }
    end
  end
end
