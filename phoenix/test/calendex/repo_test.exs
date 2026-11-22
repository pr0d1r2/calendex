defmodule Calendex.RepoTest do
  use Calendex.DataCase, async: true

  test "stores in this build's own PostgreSQL database (root C2)" do
    assert %{rows: [[database]]} = Repo.query!("SELECT current_database()")
    assert database =~ ~r/^calendex_phoenix_test/
  end
end
