defmodule Calendex do
  @moduledoc """
  The core shell: the one Repo every node stores through (root C1). It names
  no node, so any node may depend on it (phoenix C2).
  """
  use Boundary, deps: [], exports: [Repo]
end
