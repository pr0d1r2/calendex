// Slot page under load (bench:T3, D20, D32): GET `/intro-30?week=&tz=` with
// `week` and `tz` taken in turn from a fixed set, as a sequence of
// constant-arrival-rate steps (open model). Each step is its own scenario
// and its own trend, so the run reports the latency at one reference rate,
// the highest rate k6 delivered, and the peak rate whose p95 stays within
// the budget (bench:C5). No build branch (bench:C1): it reads only `TARGET`.
// The steps up to 1600/s are the published run's; 3200 and 6400 find the
// ceiling (bench:C6). A peak at the top step is only a lower bound, and the
// row says so (`peak_lower_bound`). Each step's row carries `pass` and
// `dropped` (iterations k6 could not start) and `degraded` (200s carrying
// Google's notice, counted as errors too: bench B4); `t0_ms`, `warmup_s` and
// `step_s` let bench/bench.sh time each step's CPU.
//
//   k6 run -e TARGET=http://localhost:3101 bench/slots.js
//
// SLOTS_RATES   offered rates, requests/s, in order
//               (25,50,100,200,400,800,1600,3200,6400)
// SLOTS_MAX_VUS VUs a step may use at most (2000): at a p95 within the
//               budget 2000 VUs carry 10000/s; above, a step that runs
//               out fails on delivery instead of piling up VUs
// SLOTS_STEP_S  seconds per step (30)
// SLOTS_REF_RATE  the step whose p50/p95/p99 are the run's latency (50)
// SLOTS_WARMUP_S  seconds at 20/s before the first step, not counted (15):
//               every worker, JIT and pool warm on each build alike
// ROW_JSON      file for bench/bench.sh's row
import http from "k6/http";
import exec from "k6/execution";
import { Counter, Trend } from "k6/metrics";
import { addDays, contractWeek, TARGET } from "./contract/lib.js";
import {
  BUDGET_MS,
  count,
  degraded,
  emit,
  numbers,
  peakWithinBudget,
  slotPageOk,
  stepPasses,
  TREND_STATS,
  trend,
} from "./load.js";

const RATES = numbers(__ENV.SLOTS_RATES, [25, 50, 100, 200, 400, 800, 1600, 3200, 6400]);
const MAX_VUS = numbers(__ENV.SLOTS_MAX_VUS, [2000])[0];
const STEP_S = numbers(__ENV.SLOTS_STEP_S, [30])[0];
const REF = numbers(__ENV.SLOTS_REF_RATE, [RATES.includes(50) ? 50 : RATES[0]])[0];

// Eight weeks from the current Monday (the contract week is the third):
// weeks with the seed's bookings and empty ones, inside the 60-day horizon.
const MONDAY = addDays(contractWeek(Date.now()), -14);
const WEEKS = [0, 1, 2, 3, 4, 5, 6, 7].map((w) => addDays(MONDAY, 7 * w));
const ZONES = ["Europe/Warsaw", "Europe/London", "America/New_York", "Asia/Tokyo"];
const PATHS = [];
for (const week of WEEKS) {
  for (const tz of ZONES) PATHS.push(`/intro-30?week=${week}&tz=${encodeURIComponent(tz)}`);
}

const durations = {};
const errors = {};
const degradedPages = {};
for (const rate of RATES) {
  durations[rate] = new Trend(`slots_ms_${rate}`, true);
  errors[rate] = new Counter(`slots_errors_${rate}`);
  degradedPages[rate] = new Counter(`slots_degraded_${rate}`);
}

const WARMUP_S = Number(__ENV.SLOTS_WARMUP_S === undefined ? 15 : __ENV.SLOTS_WARMUP_S);
const scenarios = {};
if (WARMUP_S > 0) {
  scenarios.warmup = {
    executor: "constant-arrival-rate",
    rate: 20,
    timeUnit: "1s",
    duration: `${WARMUP_S}s`,
    preAllocatedVUs: 10,
    maxVUs: 50,
    gracefulStop: "5s",
  };
}
RATES.forEach((rate, i) => {
  scenarios[`step_${rate}`] = {
    executor: "constant-arrival-rate",
    rate,
    timeUnit: "1s",
    duration: `${STEP_S}s`,
    preAllocatedVUs: Math.min(Math.ceil(rate / 4) + 5, 500),
    maxVUs: Math.max(Math.min(rate, MAX_VUS), 20),
    startTime: `${WARMUP_S + i * STEP_S}s`,
    gracefulStop: "10s",
    env: { STEP_RATE: String(rate) },
  };
});

// A threshold on a tagged submetric makes k6 report it, here per step;
// count>=0 never fails.
const thresholds = {};
for (const rate of RATES) thresholds[`dropped_iterations{scenario:step_${rate}}`] = ["count>=0"];

export const options = {
  scenarios,
  thresholds,
  summaryTrendStats: TREND_STATS,
};

// When the scenarios start (warm-up first), for bench/bench.sh's CPU windows.
export function setup() {
  return { t0_ms: Date.now() };
}

export default function () {
  const rate = Number(__ENV.STEP_RATE);
  const path = PATHS[exec.scenario.iterationInTest % PATHS.length];
  const res = http.get(`${TARGET}${path}`, { redirects: 0, timeout: "10s", tags: { name: "slot page" } });
  if (!rate) return; // warm-up
  durations[rate].add(res.timings.duration);
  // A 200 with Google's notice is an error too (bench B4): its slots may
  // include busy times. `degraded` counts those pages apart.
  errors[rate].add(slotPageOk(res) ? 0 : 1);
  degradedPages[rate].add(degraded(res) ? 1 : 0);
}

export function handleSummary(data) {
  const steps = RATES.map((rate) => {
    const t = trend(data, `slots_ms_${rate}`);
    const failed = count(data, `slots_errors_${rate}`);
    const step = {
      rate,
      count: t.count,
      achieved: t.count / STEP_S,
      dropped: count(data, `dropped_iterations{scenario:step_${rate}}`),
      p50: t.p50,
      p95: t.p95,
      p99: t.p99,
      error_rate: t.count ? failed / t.count : 1,
      degraded: count(data, `slots_degraded_${rate}`),
    };
    return { ...step, pass: stepPasses(step) };
  });
  const peak = peakWithinBudget(steps);
  const top = Math.max(...RATES);
  const ref = steps.find((s) => s.rate === REF) || steps[0];
  const total = steps.reduce((n, s) => n + s.count, 0);
  const failed = steps.reduce((n, s) => n + s.error_rate * s.count, 0);
  return emit({
    scenario: "slots",
    budget_ms: BUDGET_MS,
    ref_rate: ref.rate,
    p50: ref.p50,
    p95: ref.p95,
    p99: ref.p99,
    throughput: Math.max(...steps.map((s) => s.achieved)),
    peak,
    top_rate: top,
    peak_lower_bound: peak === top,
    error_rate: total ? failed / total : 1,
    t0_ms: data.setup_data ? data.setup_data.t0_ms : null,
    warmup_s: WARMUP_S,
    step_s: STEP_S,
    steps,
  });
}
