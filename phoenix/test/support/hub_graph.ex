defmodule Calendex.HubGraph do
  @moduledoc """
  Reads the node graph from phoenix/lib/SPEC.md C1 and each node's Boundary
  deps, so a node's mirror test holds its boundary to the spec (phoenix/lib
  V1): a spec edit or a boundary edit alone fails the suite.
  """
  # Test support reaches into every boundary; no node depends on it.
  use Boundary, top_level?: true, check: [in: false, out: false]

  @spec_path Path.expand("../../lib/SPEC.md", __DIR__)
  @shells [Calendex, CalendexWeb]

  @doc "Nodes `node` may use per hub C1, as sorted modules."
  @spec hub_deps(String.t()) :: [module()]
  def hub_deps(node) do
    graph()
    |> Map.fetch!(node)
    |> Enum.map(&module/1)
    |> Enum.sort()
  end

  @doc "Node modules in `boundary`'s Boundary deps, shells left out, sorted."
  @spec boundary_deps(module()) :: [module()]
  def boundary_deps(boundary) do
    boundary
    |> boundary_opts()
    |> Keyword.fetch!(:deps)
    |> Enum.reject(&(&1 in @shells))
    |> Enum.sort()
  end

  @doc "The options `boundary` passed to `use Boundary`."
  @spec boundary_opts(module()) :: keyword()
  def boundary_opts(boundary) do
    [%{opts: opts}] =
      :attributes
      |> boundary.__info__()
      |> Keyword.fetch!(Boundary)

    opts
  end

  defp graph do
    [_line, edges] =
      Regex.run(~r/^- C1: deps \(node → may use\): (.+)$/m, File.read!(@spec_path))

    edges
    |> String.split(";", trim: true)
    |> Map.new(&edge/1)
  end

  defp edge(edge) do
    [node, deps] =
      edge
      |> String.split("→")
      |> Enum.map(&String.trim/1)

    names =
      deps
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)

    {node, List.delete(names, "-")}
  end

  defp module(node), do: Module.safe_concat(Calendex, Macro.camelize(node))
end
