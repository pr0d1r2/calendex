defmodule Calendex.Availability.TimeRange do
  @moduledoc """
  A wall-clock range `[start_time, end_time)` within one local day
  (availability:V1, availability:V2), as weekly rules and date overrides
  both hold it: stored as the owner typed it, in CALENDEX_TIME_ZONE,
  never shifted to UTC (.:V4). It may not overlap a sibling range;
  touching ends do not overlap.
  """
  import Ecto.Changeset
  import Ecto.Query

  alias Calendex.Repo

  @doc """
  Checks both ends are there, start before end, then (when nothing else
  is wrong) that no range of `siblings.(changeset)` overlaps this one.
  """
  @spec validate(Ecto.Changeset.t(), (Ecto.Changeset.t() -> Ecto.Queryable.t())) ::
          Ecto.Changeset.t()
  def validate(changeset, siblings) do
    changeset
    |> validate_required([:start_time, :end_time])
    |> validate_start_before_end()
    |> validate_no_overlap(siblings)
  end

  @doc ~s(How a wall-clock time is written in values and pages: `"09:00"`.)
  @spec clock(Time.t()) :: String.t()
  def clock(%Time{} = time), do: Calendar.strftime(time, "%H:%M")

  defp validate_start_before_end(changeset) do
    start_time = get_field(changeset, :start_time)
    end_time = get_field(changeset, :end_time)

    case start_time && end_time && Time.compare(start_time, end_time) != :lt do
      true -> add_error(changeset, :end_time, "must be after the start time")
      _ok -> changeset
    end
  end

  defp validate_no_overlap(%Ecto.Changeset{valid?: false} = changeset, _siblings), do: changeset

  defp validate_no_overlap(changeset, siblings) do
    query = overlapping(changeset, siblings.(changeset))

    case Repo.exists?(query) do
      true -> add_error(changeset, :base, "overlaps another range")
      false -> changeset
    end
  end

  defp overlapping(changeset, siblings) do
    start_time = get_field(changeset, :start_time)
    end_time = get_field(changeset, :end_time)

    query = from(r in siblings, where: r.start_time < ^end_time and r.end_time > ^start_time)
    except_self(query, get_field(changeset, :id))
  end

  defp except_self(query, nil), do: query
  defp except_self(query, id), do: where(query, [r], r.id != ^id)
end
