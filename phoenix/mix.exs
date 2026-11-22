defmodule Calendex.MixProject do
  @moduledoc false
  use Mix.Project

  def project do
    [
      app: :calendex,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      # Boundary refuses a call across nodes the hub graph does not allow
      # (phoenix C2, phoenix/lib C2).
      compilers: [:boundary, :phoenix_live_view] ++ Mix.compilers(),
      test_coverage: [tool: ExCoveralls],
      dialyzer: [
        plt_local_path: "priv/plts",
        plt_add_apps: [:mix, :ex_unit],
        flags: [:error_handling, :extra_return, :missing_return, :underspecs]
      ],
      releases: [calendex: [include_executables_for: [:unix]]]
    ]
  end

  def application do
    [
      mod: {Calendex.Application, []},
      # inets: :httpc, OTP's HTTP client, for the calendar node's calls to
      # the fake Google (root C5); no HTTP client dependency is needed.
      extra_applications: [:logger, :runtime_tools, :inets]
    ]
  end

  def cli do
    [
      preferred_envs: [
        coveralls: :test,
        "coveralls.html": :test,
        "gate.schema": :test
      ]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8.1"},
      {:phoenix_ecto, "~> 4.6"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, "~> 0.21"},
      {:phoenix_html, "~> 4.2"},
      {:phoenix_live_view, "~> 1.1"},
      {:jason, "~> 1.4"},
      {:bandit, "~> 1.8"},
      {:oban, "~> 2.20"},
      {:boundary, "~> 0.10", runtime: false},
      # mail node: Swoosh over gen_smtp to SMTP_URL (root C7); tz shows
      # times in the booker's zone (root V4).
      {:swoosh, "~> 1.29"},
      {:gen_smtp, "~> 1.3"},
      {:tz, "~> 0.28"},
      # test stack (phoenix C6)
      {:lazy_html, "~> 0.1", only: :test},
      {:excoveralls, "~> 0.18", only: :test},
      {:ex_machina, "~> 2.8", only: :test},
      {:bypass, "~> 2.1", only: :test},
      # gate (phoenix C5)
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.14", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:excellent_migrations, "~> 0.1", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "ecto.setup"],
      "ecto.setup": ["ecto.create", "ecto.migrate"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      coveralls: ["ecto.create --quiet", "ecto.migrate --quiet", "coveralls"],
      "ecto.dump": &dump_structure/1
    ]
  end

  # pg_dump 18 brackets its output in `\restrict <random key>` lines, so two
  # dumps of one schema differ. The schema-from-empty check (phoenix C5)
  # diffs dumps, so the dump keeps every line but those two.
  defp dump_structure(args) do
    Mix.Task.run("ecto.dump", args)

    {opts, _rest, _invalid} =
      OptionParser.parse(args, switches: [dump_path: :string], aliases: [d: :dump_path])

    path = Keyword.get(opts, :dump_path, "priv/repo/structure.sql")

    kept =
      path
      |> File.read!()
      |> String.split("\n")
      |> Enum.reject(&String.match?(&1, ~r/^\\(un)?restrict /))

    File.write!(path, Enum.join(kept, "\n"))
  end
end
