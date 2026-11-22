defmodule Calendex.Availability.Factory do
  @moduledoc "The availability node's records, with the Rails factories' values (ExMachina)."
  use ExMachina.Ecto, repo: Calendex.Repo

  alias Calendex.Availability.AvailabilityRule
  alias Calendex.Availability.DateOverride
  alias Calendex.Availability.EventType

  @doc "A changeset's reasons by field, `%{number}` and the like filled in."
  @spec errors_on(Ecto.Changeset.t()) :: %{atom() => [String.t()]}
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Enum.reduce(opts, message, &fill/2)
    end)
  end

  defp fill({key, value}, message) when is_binary(value) or is_number(value) do
    String.replace(message, "%{#{key}}", to_string(value))
  end

  defp fill(_opt, message), do: message

  @doc "A stored event type of these fields, as the `Offering` other nodes read."
  @spec offering(keyword()) :: Calendex.Availability.Values.Offering.t()
  def offering(fields \\ []) do
    :event_type
    |> insert(fields)
    |> EventType.to_offering()
  end

  @doc "An active 30-minute event type with a unique slug."
  @spec event_type_factory() :: EventType.t()
  def event_type_factory do
    %EventType{
      slug: sequence(:slug, &"event-type-#{&1}"),
      name: "Intro call",
      duration_min: 30
    }
  end

  @doc "Monday 09:00-17:00."
  @spec rule_factory() :: AvailabilityRule.t()
  def rule_factory do
    %AvailabilityRule{weekday: 1, start_time: ~T[09:00:00], end_time: ~T[17:00:00]}
  end

  @doc "Christmas Eve 2026, 09:00-17:00 removed."
  @spec date_override_factory() :: DateOverride.t()
  def date_override_factory do
    %DateOverride{
      date: ~D[2026-12-24],
      start_time: ~T[09:00:00],
      end_time: ~T[17:00:00],
      kind: "remove"
    }
  end
end
