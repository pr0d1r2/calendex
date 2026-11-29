{
  # calendex's dev shell (nix §C): pklith's shell (hk, pkl, git, pklith and
  # every tool the generated nix/pklith.nix names), plus the toolchains of
  # the three builds, the fake Google's Rust, the local services and the
  # spec tools. One nixpkgs, followed from nixpkgs-lock (paradigm/V20).
  description = "calendex -- one scheduler, built in Rails, Phoenix and Go";

  nixConfig = {
    extra-substituters = [ "https://pr0d1r2.cachix.org" ];
    extra-trusted-public-keys = [
      "pr0d1r2.cachix.org-1:NfWjbhgAj41byXhCKiaE+av3Vnphm1fTezHXEGsiQIM="
    ];
  };

  inputs = {
    nixpkgs-lock.url = "git+https://github.com/pr0d1r2/nixpkgs-lock?ref=main&shallow=1";
    nixpkgs.follows = "nixpkgs-lock/nixpkgs";
    pklith.url = "git+https://github.com/pr0d1r2/pklith?ref=main&shallow=1";
    pklith.inputs.nixpkgs-lock.follows = "nixpkgs-lock";
  };

  outputs =
    {
      nixpkgs,
      pklith,
      ...
    }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-darwin"
        "x86_64-linux"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
      specTools =
        pkgs:
        let
          catalog = pklith.legacyPackages.${pkgs.stdenv.hostPlatform.system}.catalog;
        in
        [
          catalog.microlith
          catalog.sherd
          catalog.itok
        ];
      # One BEAM for the Phoenix build: Elixir 1.19 on OTP 28.
      beam = pkgs: pkgs.beam.packages.erlang_28;
      toolchains = pkgs: [
        # rails (rails C1): Ruby 3.4 with what native gems link against.
        pkgs.ruby_3_4
        pkgs.libyaml
        pkgs.openssl
        # phoenix (phoenix C1)
        (beam pkgs).erlang
        (beam pkgs).elixir_1_19
        # go (go C1, C3, C5)
        pkgs.go
        pkgs.sqlc
        pkgs.templ
        pkgs.goose
        pkgs.golangci-lint
        pkgs.govulncheck
        pkgs.go-licenses
        pkgs.go-arch-lint
        # fixtures (fixtures C1): the fake Google
        pkgs.rustc
        pkgs.cargo
        pkgs.clippy
        pkgs.rustfmt
        # services and benchmark (nix C3, bench C1)
        pkgs.postgresql_18
        pkgs.mailpit
        pkgs.k6
        pkgs.process-compose
        # gate scripts (scripts §C)
        pkgs.bats
        pkgs.shellcheck
        # analytics (analytics C2): PySpark 4.1.1 runs local Spark from its
        # own bundled jars, and analytics/connect.sh starts the Spark
        # Connect server from the same jars. pkgs.spark (4.0.1) is not
        # used: its server dropped ~1 in 4 requests from the Go client
        # (analytics B1). JDK 21 is the JDK nixpkgs builds Spark against.
        pkgs.jdk21
        (pkgs.python3.withPackages (ps: [
          ps.pyspark
          ps.pyarrow
          ps.psycopg
          ps.pytest
        ]))
        pkgs.ruff
      ];
    in
    {
      devShells = forAll (pkgs: {
        default =
          (pklith.lib.devShell {
            inherit pkgs;
            src = ./.;
            packages = toolchains pkgs ++ specTools pkgs;
          }).overrideAttrs
            (old: {
              # Every tool and cache stays inside the checkout (nix C2),
              # under its top level, not $PWD (nix B3): nix/shell-env.sh.
              shellHook = (old.shellHook or "") + ''
                . "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/nix/shell-env.sh"
              '';
            });
      });
    };
}
