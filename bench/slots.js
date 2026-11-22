// Slot page under load (bench:T3, D20, D32): GET `/intro-30?week=&tz=` with
// `week` and `tz` taken in turn from a fixed set, as a sequence of
// constant-arrival-rate steps (open model). Each step is its own scenario
// and its own trend, so the run reports the latency at one reference rate,
// the highest rate k6 delivered, and the peak rate whose p95 stays within
// the budget (bench:C5). No build branch (bench:C1): it reads only `TARGET`.
//
//   k6 run -e TARGET=http://localhost:3101 bench/slots.js
//
// SLOTS_RATES   offered rates, requests/s, in order (25,50,100,200,400,800,1600)
// SLOTS_STEP_S  seconds per step (30)
// SLOTS_REF_RATE  the step whose p50/p95/p99 are the run's latency (50)
// SLOTS_WARMUP_S  seconds at 20/s before the first step, not counted (15):
//               every worker, JIT and pool warm on each build alike
// ROW_JSON      file for bench/bench.sh's row
import http from "k6/http";
import exec from "k6/execution";
import { Counter, Trend } from "k6/metrics";
import { addDays, contractWeek, TARGET } from "./contract/lib.js";
import { BUDGET_MS, count, emit, numbers, peakWithinBudget, TREND_STATS, trend } from "./load.js";

const RATES = numbers(__ENV.SLOTS_RATES, [25, 50, 100, 200, 400, 800, 1600]);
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
for (const rate of RATES) {
  durations[rate] = new Trend(`slots_ms_${rate}`, true);
  errors[rate] = new Counter(`slots_errors_${rate}`);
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
    maxVUs: Math.max(rate, 20),
    startTime: `${WARMUP_S + i * STEP_S}s`,
    gracefulStop: "10s",
    env: { STEP_RATE: String(rate) },
  };
});

export const options = {
  scenarios,
  summaryTrendStats: TREND_STATS,
};

export default function () {
  const rate = Number(__ENV.STEP_RATE);
  const path = PATHS[exec.scenario.iterationInTest % PATHS.length];
  const res = http.get(`${TARGET}${path}`, { redirects: 0, timeout: "10s", tags: { name: "slot page" } });
  if (!rate) return; // warm-up
  durations[rate].add(res.timings.duration);
  errors[rate].add(res.status === 200 ? 0 : 1);
}

export function handleSummary(data) {
  const steps = RATES.map((rate) => {
    const t = trend(data, `slots_ms_${rate}`);
    const failed = count(data, `slots_errors_${rate}`);
    return {
      rate,
      count: t.count,
      achieved: t.count / STEP_S,
      p50: t.p50,
      p95: t.p95,
      p99: t.p99,
      error_rate: t.count ? failed / t.count : 1,
    };
  });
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
    peak: peakWithinBudget(steps),
    error_rate: total ? failed / total : 1,
    steps,
  });
}
