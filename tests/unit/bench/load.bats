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
import { degraded, slotPageOk } from "$load_js";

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
