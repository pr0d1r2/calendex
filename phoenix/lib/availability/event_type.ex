defmodule Calendex.Availability.EventType do
  @moduledoc """
  What the owner offers to book (availability §I `event_types`,
  availability:V1): its slug is the booker's path `/:slug`, so it may not
  take a first path segment the app already serves. The admin form edits
  the questions as text (`questions_text`, `Calendex.Availability.Questions`).
  """
  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Calendex.Availability.Questions
  alias Calendex.Availability.Values.Offering
  alias Calendex.Availability.Values.Question
  alias Calendex.Repo

  @slug ~r/\A[a-z0-9-]+\z/

  # First path segments root §I and the stack serve (availability README).
  @reserved ~w(admin assets b login logout oauth rails up)

  @texts [:slug, :name]

  # Cast with no empty values: a blank one is "is invalid", not the default.
  @settings [
    :duration_min,
    :buffer_before_min,
    :buffer_after_min,
    :min_notice_min,
    :horizon_days,
    :active,
    :questions_text
  ]

  @required [:slug, :name] ++ (@settings -- [:questions_text])

  @minutes [:buffer_before_min, :buffer_after_min, :min_notice_min]

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @type t :: %__MODULE__{}

  schema "event_types" do
    field :slug, :string
    field :name, :string
    field :duration_min, :integer
    field :buffer_before_min, :integer, default: 0
    field :buffer_after_min, :integer, default: 0
    field :min_notice_min, :integer, default: 0
    field :horizon_days, :integer, default: 60
    field :questions, {:array, :map}, default: []
    field :active, :boolean, default: true
    field :questions_text, :string, virtual: true

    timestamps()
  end

  @doc "First path segments a slug may not take."
  @spec reserved_slugs() :: [String.t()]
  def reserved_slugs, do: @reserved

  @doc """
  The admin form's changes, checked (availability:V1). `questions_text`,
  when sent, replaces the questions, an empty text included. A blank
  field is refused, as in Rails, not replaced by the column default
  (Ecto's `empty_values` would turn a blank buffer into 0).
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(event_type, params) do
    event_type
    |> cast(params, @settings, empty_values: [])
    |> cast(params, @texts, empty_values: empty_values())
    |> put_questions()
    |> validate_required(@required)
    |> validate_format(:slug, @slug)
    |> validate_exclusion(:slug, @reserved, message: "is reserved")
    |> validate_number(:duration_min, greater_than_or_equal_to: 5, less_than_or_equal_to: 480)
    |> validate_minutes()
    |> validate_number(:horizon_days, greater_than_or_equal_to: 1)
    |> validate_questions()
    |> unsafe_validate_unique(:slug, Repo)
    |> unique_constraint(:slug, name: :index_event_types_on_slug)
  end

  @doc "The record with its questions as the admin form's text, for the edit form."
  @spec with_text(t()) :: t()
  def with_text(%__MODULE__{questions: questions} = event_type) do
    %{event_type | questions_text: Questions.text(questions)}
  end

  @doc "Every event type, inactive too, by name (the admin list)."
  @spec all() :: [t()]
  def all do
    query = from(e in __MODULE__, order_by: [e.name, e.id])
    Repo.all(query)
  end

  @doc "Active ones as `Offering`s, by name (root §I `/`)."
  @spec offerings() :: [Offering.t()]
  def offerings do
    listed()
    |> Repo.all()
    |> Enum.map(&to_offering/1)
  end

  @doc "The active one at `/:slug` as an `Offering`, or nil."
  @spec offering(String.t()) :: Offering.t() | nil
  def offering(slug) do
    listed()
    |> Repo.get_by(slug: slug)
    |> to_offering()
  end

  @doc "Any one by id, active or not, as an `Offering`, or nil."
  @spec offering_by_id(integer()) :: Offering.t() | nil
  def offering_by_id(id) do
    __MODULE__
    |> Repo.get(id)
    |> to_offering()
  end

  @doc "The booker-side value other nodes read (availability §I)."
  @spec to_offering(t() | nil) :: Offering.t() | nil
  def to_offering(nil), do: nil

  def to_offering(%__MODULE__{} = event_type) do
    %Offering{
      id: event_type.id,
      slug: event_type.slug,
      name: event_type.name,
      duration_min: event_type.duration_min,
      buffer_before_min: event_type.buffer_before_min,
      buffer_after_min: event_type.buffer_after_min,
      min_notice_min: event_type.min_notice_min,
      horizon_days: event_type.horizon_days,
      questions: Enum.map(event_type.questions, &question/1)
    }
  end

  defp listed, do: from(e in __MODULE__, where: e.active, order_by: [e.name, e.id])

  defp question(%{"key" => key, "label" => label, "required" => required}) do
    %Question{key: key, label: label, required: required}
  end

  defp put_questions(changeset) do
    case fetch_change(changeset, :questions_text) do
      {:ok, text} -> put_change(changeset, :questions, Questions.parse(text))
      :error -> changeset
    end
  end

  defp validate_minutes(changeset) do
    Enum.reduce(@minutes, changeset, &validate_number(&2, &1, greater_than_or_equal_to: 0))
  end

  defp validate_questions(changeset) do
    questions = get_field(changeset, :questions)

    case Questions.valid?(questions) do
      true -> changeset
      false -> add_error(changeset, :questions, "is invalid")
    end
  end
end
