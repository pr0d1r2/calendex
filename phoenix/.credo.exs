# Credo with every check on (phoenix C5, the rubocop "all cops" row): the
# default set plus every opt-in check of Credo 1.7. A check turned off
# carries its reason here. ABCSize stands in for flog, DuplicatedCode for
# flay (bench/parity.md).
%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/", "config/", "priv/repo/", "mix.exs"], excluded: []},
      strict: true,
      color: false,
      checks: [
        {Credo.Check.Consistency.MultiAliasImportRequireUse, []},
        {Credo.Check.Consistency.UnusedVariableNames, []},
        {Credo.Check.Design.DuplicatedCode, [mass_threshold: 25]},
        {Credo.Check.Design.SkipTestWithoutComment, []},
        {Credo.Check.Readability.AliasAs, []},
        {Credo.Check.Readability.BlockPipe, []},
        {Credo.Check.Readability.ImplTrue, []},
        {Credo.Check.Readability.MultiAlias, []},
        {Credo.Check.Readability.NestedFunctionCalls, []},
        {Credo.Check.Readability.OneArityFunctionInPipe, []},
        {Credo.Check.Readability.OnePipePerLine, []},
        {Credo.Check.Readability.SeparateAliasRequire, []},
        {Credo.Check.Readability.SingleFunctionToBlockPipe, []},
        {Credo.Check.Readability.SinglePipe, []},
        # mix.exs callbacks and migration up/down are called by Mix and Ecto only.
        {Credo.Check.Readability.Specs,
         [files: %{excluded: ["mix.exs", "priv/repo/migrations/"]}]},
        {Credo.Check.Readability.StrictModuleLayout, []},
        {Credo.Check.Readability.WithCustomTaggedTuple, []},
        {Credo.Check.Refactor.ABCSize, [max_size: 30]},
        {Credo.Check.Refactor.AppendSingleItem, []},
        {Credo.Check.Refactor.CondInsteadOfIfElse, []},
        {Credo.Check.Refactor.DoubleBooleanNegation, []},
        {Credo.Check.Refactor.FilterReject, []},
        {Credo.Check.Refactor.IoPuts, []},
        {Credo.Check.Refactor.MapMap, []},
        # The shells wire Phoenix together (use-macros count each module); a
        # node's dependencies are Boundary's to refuse (phoenix C2).
        {Credo.Check.Refactor.ModuleDependencies,
         [
           files: %{
             excluded: [
               "lib/calendex_web.ex",
               "lib/calendex_web/endpoint.ex",
               # The router names every node that mounts routes; Boundary
               # checks those deps explicitly (phoenix/lib/auth B1).
               "lib/calendex_web/router.ex",
               "lib/calendex/application.ex"
             ]
           }
         ]},
        {Credo.Check.Refactor.NegatedIsNil, []},
        {Credo.Check.Refactor.PassAsyncInTestCases, []},
        {Credo.Check.Refactor.PipeChainStart, []},
        {Credo.Check.Refactor.RejectFilter, []},
        {Credo.Check.Refactor.UtcNowTruncate, []},
        {Credo.Check.Refactor.VariableRebinding, []},
        {Credo.Check.Warning.LazyLogging, []},
        {Credo.Check.Warning.LeakyEnvironment, []},
        {Credo.Check.Warning.MapGetUnsafePass, []},
        {Credo.Check.Warning.MixEnv, []},
        {Credo.Check.Warning.UnsafeToAtom, []}
      ]
    }
  ]
}
