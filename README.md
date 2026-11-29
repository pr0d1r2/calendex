# calendex

A minimal self-hosted scheduler, in the spirit of Calendly, for one owner:
event types, weekly availability, free slots, booking with a calendar
invite, cancel, reschedule and a 24 h reminder. It is built four times
from one specification, on one machine, to answer one question: **should
Rails be replaced by Phoenix or Go for this kind of application?**

This is a research project. Nothing here runs in production, and Google
is a local fake (`fixtures/`).

## The four builds

| build | stack | port |
|---|---|---|
| `rails/` | Rails 8, Hotwire, Solid Queue, packwerk packs | 3101 |
| `phoenix/` | Phoenix LiveView, Ecto, Oban, Boundary | 3102 |
| `go/` (chi) | chi, templ + htmx, pgx + sqlc, River | 3103 |
| `go/` (Fiber) | the same Go module and core, with Fiber v3 on fasthttp in place of chi | 3104 |

Every build serves the same paths, form fields and element ids (root
V1). A shared contract suite (`bench/contract/`, 58 checks) proves it
before any load run.

## The answer

Root C17 fixed the rule before any number was read (owner, 2026-11-22):
a challenger replaces Rails if it is at least 2× better in at least 2 of
3 scenarios, with an error rate no worse and no more open tooling gaps.

With the fake Google answering in 50 ms (the deciding setting), on the
clean runs of 2026-11-29 and 2026-11-29:

| | slot page peak | booking p95 | race p95 | verdict |
|---|---|---|---|---|
| Rails | 200/s | 93 ms | 181 ms | - |
| Phoenix | 1600/s (8×) | 64 ms (1.45×) | 82 ms (2.20×) | replace Rails |
| Go, chi | 6400/s (32×) | 59 ms (1.57×) | 79 ms (2.28×) | replace Rails |
| Go, Fiber | 6400/s (32×) | 59 ms (1.58×) | 79 ms (2.29×) | replace Rails |

All three challengers replace Rails. The slot-page peak is the decisive
win. The race win (50 people booking one slot at once) clears the bar
but sits close to it for Phoenix. No build wins on booking latency
alone. Both Go stacks pass 6400/s and fail 12800/s, where the whole
machine (k6 included) runs out of cores, so their real peaks are higher.
Fiber matches chi on latency and uses 9–11 % less CPU at the top steps.

Read more:

- `bench/results/2026-11-29-rerun/verdict.md`: the latest verdict and how firm
  each win is.
- `bench/results/2026-11-29/verdict.md`: the first clean run of all four
  builds, and the choice of how errors are compared.
- `bench/parity.md`: the tooling gaps per build (Rails 22, Phoenix 17,
  Go 14, Fiber 15).
- `bench/effort.md`: what each wave of agent work cost, and its defects.

## Learning from it

- `corpus/`: every product feature side by side across the four builds,
  written for a Rails developer learning Phoenix and Go, with exercises.
  The gate checks that every path and symbol it cites still exists.
- `analytics/`: a side node computing the same booking analytics in
  PostgreSQL, plain Go over Parquet, PySpark and Go over Spark Connect,
  with one fixture all four must match.
- `bench/learnings.md`: techniques one build had that another should copy.

## How it is built

The root `SPEC.md` is law. Each directory with a `SPEC.md` is a node
that owns its part (§F in the root spec lists them). Work happens in
waves recorded with a `Paradigm-Stage:` trailer on every commit. Bugs are
written back into the spec that should have prevented them (§B rows,
each with an invariant where one helps).

## Running it

Everything comes from the Nix flake. From the repository root:

```sh
nix develop                      # toolchains for every build
process-compose up               # PostgreSQL, Mailpit, fake Google
nix develop -c hk check --all    # the full gate: every build's tests and linters
bench/run.sh <build>             # start one build as the bench runs it
bench/run-contract.sh <build>    # run the contract suite against it
bench/stop.sh <build>            # stop it
```

Enter the dev shell from the repository root only: entering it from a
subdirectory creates a stray `.data/` there.
