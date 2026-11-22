defmodule Calendex.Booking.Commit do
  @moduledoc """
  One booking change and its job in one transaction (.:V6), retried when
  PostgreSQL breaks a deadlock. Two inserts of overlapping ranges each
  check the exclusion constraint against the other's uncommitted row and
  wait for it, so under a race (.:V2) PostgreSQL aborts one of them with
  `40P01` (booking B2). The aborted change runs again, from a fresh
  transaction, and then meets the committed winner as an exclusion
  violation (409), or commits once the other one rolled back; after the
  last try it is taken.
  """

  alias Calendex.Repo

  @tries 3

  @doc "Runs `fun` in a transaction as `Repo.transact/1`, retrying deadlocks."
  @spec run((-> {:ok, term()} | {:error, term()}), pos_integer()) ::
          {:ok, term()} | {:error, term()}
  def run(fun, tries \\ @tries) do
    Repo.transact(fun)
  rescue
    error in Postgrex.Error ->
      case {error.postgres, tries} do
        {%{code: :deadlock_detected}, 1} -> {:error, :taken}
        {%{code: :deadlock_detected}, _more} -> run(fun, tries - 1)
        _other -> reraise error, __STACKTRACE__
      end
  end
end
