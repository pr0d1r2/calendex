defmodule Mix.Tasks.Gate.Licenses do
  @shortdoc "Refuses a dependency whose licence is not on the allow-list"
  @moduledoc """
  Licence allow-list (phoenix C5, the rails `licenses` row). The repository
  is MIT (root C13); a Hex package in deps/ passes when one of the licences
  its hex_metadata.config declares is allowed, or when it is an exception
  below, each with why it was accepted. licensir, which C5 names, calls
  `Mix.Dep.loaded/1`, gone in Elixir 1.19 (bench/parity.md).

      mix gate.licenses
      mix gate.licenses --deps-path other/deps
  """
  # A gate tool, not product code: it reaches no node and no node reaches it.
  use Boundary, top_level?: true, deps: []
  use Mix.Task

  @allowed ~w(MIT Apache-2.0 BSD-2-Clause BSD-3-Clause ISC)
  @exceptions %{
    "cowboy_telemetry" => "declares \"Apache2.0\", a misspelt Apache-2.0; test only, via bypass",
    "yamerl" =>
      "declares \"BSD2-Clause\", a misspelt BSD-2-Clause; mix_audit dependency, dev only"
  }

  @impl Mix.Task
  def run(args) do
    {opts, _rest} = OptionParser.parse!(args, strict: [deps_path: :string])

    case offenders(Keyword.get(opts, :deps_path, Mix.Project.deps_path())) do
      [] -> Mix.shell().info("every dependency licence is allowed")
      found -> Mix.raise("licence not allowed: " <> Enum.map_join(found, ", ", &describe/1))
    end
  end

  @doc "Packages under `deps_path` with no allowed licence, as `{name, licences}`."
  @spec offenders(Path.t()) :: [{String.t(), [String.t()]}]
  def offenders(deps_path) do
    deps_path
    |> Path.join("*/hex_metadata.config")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.map(&licences/1)
    |> Enum.reject(&allowed?/1)
  end

  defp licences(metadata) do
    {:ok, terms} = :file.consult(metadata)
    package = Path.dirname(metadata)
    {Path.basename(package), :proplists.get_value("licenses", terms, [])}
  end

  defp allowed?({name, licences}) do
    Map.has_key?(@exceptions, name) or Enum.any?(licences, &(&1 in @allowed))
  end

  defp describe({name, licences}), do: "#{name} (#{Enum.join(licences, ", ")})"
end
