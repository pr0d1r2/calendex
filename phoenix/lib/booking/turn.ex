defmodule Calendex.Booking.Turn do
  @moduledoc """
  The order of a booking's notice jobs (.:V6): one at a time, in the
  order queued, and each step a job finished kept across its retries.

  Oban OSS has no per-key concurrency, so a job first asks `ahead?/1`
  whether an earlier notice job of its booking is still unfinished
  (available, scheduled, executing, retryable or suspended), and snoozes
  while one is. Only the oldest unfinished job of a booking ever runs, so
  a cancel's delete never races the confirmation's insert (booking B8).
  Nothing is held while a job waits or calls Google: an advisory lock
  inside a transaction would keep a database connection for the whole
  2 s calendar call and its retry. Lifeline frees a job stuck executing
  after a crash.

  `done/3` keeps a finished step on the stored job's `meta` (one `||`
  merge, which Oban's own acks never overwrite), so a retry after a
  failed mail repeats no calendar call (.:V6). A job never queued, as a
  test builds one, has no id: nothing is ahead and nothing is kept.
  """
  import Ecto.Query

  alias Calendex.Repo

  @unfinished ~w(available scheduled executing retryable suspended)

  @doc "Whether an earlier notice job of the same booking is still unfinished."
  @spec ahead?(Oban.Job.t()) :: boolean()
  def ahead?(%Oban.Job{id: nil}), do: false

  def ahead?(%Oban.Job{id: id, worker: worker, args: %{"id" => booking}}) do
    query =
      from(j in Oban.Job,
        where:
          j.worker == ^worker and j.state in @unfinished and j.id < ^id and
            fragment("?->>'id' = ?", j.args, ^to_string(booking))
      )

    Repo.exists?(query)
  end

  @doc "What an earlier attempt kept for that step, or nil."
  @spec step(Oban.Job.t(), String.t()) :: term()
  def step(%Oban.Job{meta: meta}, name), do: Map.get(meta, name)

  @doc "Whether an earlier attempt finished that step."
  @spec done?(Oban.Job.t(), String.t()) :: boolean()
  def done?(job, name), do: step(job, name) == true

  @doc "Keeps that step's value on the stored job, for its next attempt."
  @spec done(Oban.Job.t(), String.t(), term()) :: :ok
  def done(%Oban.Job{id: nil}, _name, _value), do: :ok

  def done(%Oban.Job{id: id}, name, value) do
    kept = %{name => value}

    query =
      from(j in Oban.Job,
        where: j.id == ^id,
        update: [set: [meta: fragment("? || ?", j.meta, type(^kept, :map))]]
      )

    Repo.update_all(query, [])
    :ok
  end
end
