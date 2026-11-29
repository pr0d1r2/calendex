#!/usr/bin/env bats
# Unit tests of bench/load.js, run in k6's own engine (bench:T1): a script
# that imports the helpers and fails its threshold when one check fails.

setup() {
  load_js=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)/load.js
  script="$BATS_TEST_TMPDIR/load_test.js"
}

# Runs the checks given as JS object entries `"name": () => bool` in k6.
run_checks() {
  cat >"$script" <<EOF
import { check } from "k6";
import { BUDGET_MS, degraded, peakWithinBudget, slotPageOk, stepPasses } from "$load_js";

export const options = { vus: 1, iterations: 1, thresholds: { checks: ["rate==1"] } };

export default function () {
  check(null, { $1 });
}
EOF
  run k6 run --quiet --no-color "$script"
}

@test "slotPageOk passes a 200 slot page" {
  run_checks '"200 page": () => slotPageOk({ status: 200, body: "<button id=\"slot-1767600000\">" })'
  [ "$status" -eq 0 ]
}

@test "slotPageOk fails a 200 page with Google's notice (bench B4, root V5)" {
  run_checks '"notice page": () => slotPageOk({ status: 200, body: "<p id=\"google-notice\">x</p><button id=\"slot-1\">" })'
  [ "$status" -eq 99 ] # thresholds crossed: the check failed
}

@test "degraded spots the notice and nothing else" {
  run_checks '"notice": () => degraded({ body: "<p id=\"google-notice\">" }), "plain": () => !degraded({ body: "<p id=\"time-zone\">" }), "no body": () => !degraded({ body: null })'
  [ "$status" -eq 0 ]
}

@test "slotPageOk fails any status but 200" {
  run_checks '"503 page": () => slotPageOk({ status: 503, body: "" })'
  [ "$status" -eq 99 ] # thresholds crossed: the check failed
}

# A step on every edge of bench:C5: p95 at the budget, errors at 1 %,
# delivery at 95 %. Each check below moves one field over its edge.
ok_step='{ rate: 100, count: 3000, achieved: 95, p95: 200, error_rate: 0.01 }'

@test "stepPasses: a step on every edge of bench:C5 passes; the budget is 200 ms" {
  run_checks "\"edges\": () => stepPasses($ok_step), \"budget\": () => BUDGET_MS === 200"
  [ "$status" -eq 0 ]
}

@test "stepPasses: over the p95 budget, over 1 % errors, under 95 % delivered, no samples or no p95 fail" {
  run_checks "\"p95\": () => !stepPasses({ ...$ok_step, p95: 200.1 }),
    \"errors\": () => !stepPasses({ ...$ok_step, error_rate: 0.0101 }),
    \"delivery\": () => !stepPasses({ ...$ok_step, achieved: 94.9 }),
    \"empty\": () => !stepPasses({ ...$ok_step, count: 0 }),
    \"no p95\": () => !stepPasses({ ...$ok_step, p95: null })"
  [ "$status" -eq 0 ]
}

@test "a failing check fails the run, so the checks above can fail" {
  run_checks "\"wrong\": () => stepPasses({ ...$ok_step, p95: 900 })"
  [ "$status" -eq 99 ]
}

@test "peakWithinBudget: the highest passing rate, even above a failing step; 0 when none passes" {
  run_checks "\"peak\": () => peakWithinBudget([{ ...$ok_step, rate: 25, achieved: 25 }, { ...$ok_step, rate: 50, achieved: 50, p95: 900 }, { ...$ok_step, rate: 100 }]) === 100,
    \"none\": () => peakWithinBudget([{ ...$ok_step, p95: 900 }]) === 0,
    \"empty\": () => peakWithinBudget([]) === 0"
  [ "$status" -eq 0 ]
}
