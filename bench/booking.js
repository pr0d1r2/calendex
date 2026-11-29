// Single booking under load (bench:T3, D20): GET the slot page, POST a free
// slot, follow the 303 to `/b/:token`; every iteration books its own slot,
// at a constant arrival rate (open model). No build branch (bench:C1): it
// reads only `TARGET`.
//
//   k6 run -e TARGET=http://localhost:3101 bench/booking.js
//
// The free slots come from `intro-30`'s slot pages for the weeks 4, 5 and
// 6 after the contract week, which the seed leaves empty (bench/seed.sql)
// and the contract suite and bench/race.js never touch; setup() reads them
// once, iteration n books slot n. The bookers' emails are
// `load-<n>@example.com`: bench/bench.sh deletes those rows before each
// run, so every run finds the same slots free. A run plans
// BOOKING_RATE x BOOKING_DURATION_S bookings and fails in setup when the
// pages show fewer free slots.
//
// BOOKING_RATE        bookings started per second (5)
// BOOKING_DURATION_S  seconds (30)
// ROW_JSON            file for bench/bench.sh's row
import http from "k6/http";
import exec from "k6/execution";
import { Counter, Trend } from "k6/metrics";
import { addDays, contractWeek, formState, isoUtc, locationPath, slotIds, TARGET } from "./contract/lib.js";
import { BUDGET_MS, count, emit, numbers, TREND_STATS, trend } from "./load.js";

const SLUG = "intro-30";
const TZ = "Europe/Warsaw";
const RATE = numbers(__ENV.BOOKING_RATE, [5])[0];
const DURATION_S = numbers(__ENV.BOOKING_DURATION_S, [30])[0];
const PLANNED = RATE * DURATION_S;

const pageMs = new Trend("booking_page_ms", true);
const postMs = new Trend("booking_post_ms", true);
const flowMs = new Trend("booking_flow_ms", true);
const booked = new Counter("booking_303");
const failed = new Counter("booking_errors");

export const options = {
  scenarios: {
    booking: {
      executor: "constant-arrival-rate",
      rate: RATE,
      timeUnit: "1s",
      duration: `${DURATION_S}s`,
      preAllocatedVUs: Math.max(RATE * 2, 5),
      maxVUs: Math.max(RATE * 20, 20),
      gracefulStop: "15s",
    },
  },
  summaryTrendStats: TREND_STATS,
};

function pagePath(week) {
  return `/${SLUG}?week=${week}&tz=${encodeURIComponent(TZ)}`;
}

export function setup() {
  const contract = contractWeek(Date.now());
  const slots = [];
  for (const offset of [28, 35, 42]) {
    const week = addDays(contract, offset);
    const res = http.get(`${TARGET}${pagePath(week)}`, { redirects: 0 });
    if (res.status !== 200) throw new Error(`slot page ${week}: status ${res.status}`);
    for (const id of slotIds(res.body)) slots.push({ week, startAt: isoUtc(id) });
  }
  if (slots.length < PLANNED) {
    throw new Error(`${slots.length} free slots for ${PLANNED} planned bookings; lower BOOKING_RATE or BOOKING_DURATION_S`);
  }
  return { slots };
}

export default function (data) {
  const n = exec.scenario.iterationInTest;
  const slot = data.slots[n % data.slots.length];
  const page = http.get(`${TARGET}${pagePath(slot.week)}`, { redirects: 0, tags: { name: "slot page" } });
  pageMs.add(page.timings.duration);
  if (page.status !== 200) {
    failed.add(1);
    return;
  }
  const state = formState(page, `/${SLUG}/bookings`);
  const fields = Object.assign({}, state.fields, {
    start_at: slot.startAt,
    tz: TZ,
    name: `Load booker ${n}`,
    email: `load-${n}@example.com`,
  });
  const res = http.post(`${TARGET}/${SLUG}/bookings`, fields, {
    redirects: 0,
    headers: Object.assign({ "Content-Type": "application/x-www-form-urlencoded" }, state.headers),
    tags: { name: "POST booking" },
  });
  postMs.add(res.timings.duration);
  const location = locationPath(res);
  if (res.status !== 303 || !location.startsWith("/b/")) {
    failed.add(1);
    console.log(`unexpected=${res.status} start_at=${slot.startAt}`);
    return;
  }
  const confirmation = http.get(`${TARGET}${location}`, { redirects: 0, tags: { name: "/b/:token" } });
  if (confirmation.status !== 200) {
    failed.add(1);
    return;
  }
  booked.add(1);
  flowMs.add(page.timings.duration + res.timings.duration + confirmation.timings.duration);
}

export function handleSummary(data) {
  const post = trend(data, "booking_post_ms");
  const flow = trend(data, "booking_flow_ms");
  const ok = count(data, "booking_303");
  const errors = count(data, "booking_errors");
  const attempts = ok + errors;
  return emit({
    scenario: "booking",
    budget_ms: BUDGET_MS,
    rate: RATE,
    duration_s: DURATION_S,
    p50: post.p50,
    p95: post.p95,
    p99: post.p99,
    flow_p95: flow.p95,
    page_p95: trend(data, "booking_page_ms").p95,
    throughput: ok / DURATION_S,
    peak: null,
    booked: ok,
    error_rate: attempts ? errors / attempts : 1,
  });
}
