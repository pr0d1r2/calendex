// 50-way booking race (bench:T3, bench:V2, root V2): 50 VUs POST the same
// free slot of `intro-30` at once over real HTTP. Exactly one 303 and 49
// 409, nothing else. No build branch (bench:C1): it reads only `TARGET`.
//
//   k6 run -e TARGET=http://localhost:3101 bench/race.js
//   k6 run -e TARGET=http://localhost:3101 -e CANCEL=/b/<token> bench/race.js
//
// Each VU has its own cookie jar (k6 default) and first GETs the slot page
// for its session cookie and CSRF token, then waits for one shared instant
// so the 50 POSTs leave together. The winner prints `winner=/b/<token>`;
// `bench/run-race.sh` cancels it with `CANCEL=` so the next run finds the
// slot free again. Every response other than 303 and 409 prints
// `unexpected=<status>`. The summary is one line:
// `race 303=.. 409=.. other=..`.
import { check, sleep } from "k6";
import { Counter, Trend } from "k6/metrics";
import { contractWeek, formState, get, isoUtc, locationPath, post, slotIds } from "./contract/lib.js";
import { emit, TREND_STATS, trend } from "./load.js";

const VUS = 50;
const SLUG = "intro-30";
const TZ = "Europe/Warsaw";
const CANCEL = __ENV.CANCEL || "";
// Time every VU gets for its GET before the POSTs leave together.
const DELAY_MS = Number(__ENV.RACE_DELAY_MS || 5000);

const won = new Counter("race_303");
const taken = new Counter("race_409");
const other = new Counter("race_other");
// The 50 racing POSTs only, for bench/bench.sh's latency row (bench:T4).
const postMs = new Trend("race_post_ms", true);

export const options = CANCEL
  ? {
      scenarios: { cancel: { executor: "per-vu-iterations", vus: 1, iterations: 1 } },
      thresholds: { checks: ["rate==1"] },
    }
  : {
      scenarios: {
        race: { executor: "per-vu-iterations", vus: VUS, iterations: 1, maxDuration: "2m" },
      },
      thresholds: {
        race_303: ["count==1"],
        race_409: [`count==${VUS - 1}`],
        race_other: ["count==0"],
      },
      summaryTrendStats: TREND_STATS,
    };

function slotPagePath(week) {
  return `/${SLUG}?week=${week}&tz=${encodeURIComponent(TZ)}`;
}

// One free slot of the contract week (its last, away from the suite's
// first slots), and the instant the POSTs leave.
export function setup() {
  if (CANCEL) return {};
  const res = get(slotPagePath(contractWeek(Date.now())));
  const ids = slotIds(res.body);
  if (res.status !== 200 || ids.length === 0) {
    throw new Error(`no free slot on the slot page: status ${res.status}`);
  }
  return { startAt: isoUtc(ids[ids.length - 1]), goAt: Date.now() + DELAY_MS };
}

function race(data) {
  const week = contractWeek(Date.now());
  const state = formState(get(slotPagePath(week)), `/${SLUG}/bookings`);
  const wait = data.goAt - Date.now();
  if (wait > 0) sleep(wait / 1000);
  const res = post(
    `/${SLUG}/bookings`,
    { start_at: data.startAt, tz: TZ, name: `Racer ${__VU}`, email: `racer-${__VU}@example.com` },
    state,
  );
  postMs.add(res.timings.duration);
  won.add(res.status === 303 ? 1 : 0);
  taken.add(res.status === 409 ? 1 : 0);
  other.add(res.status === 303 || res.status === 409 ? 0 : 1);
  if (res.status === 303) console.log(`winner=${locationPath(res)}`);
  else if (res.status !== 409) console.log(`unexpected=${res.status}`);
}

// Cancels the booking at CANCEL (`/b/<token>`) through its cancel form.
function cancel() {
  const page = get(CANCEL);
  const res = post(`${CANCEL}/cancel`, {}, formState(page, `${CANCEL}/cancel`));
  check(res, { "cancel is 303": (r) => r.status === 303 });
}

export default function (data) {
  if (CANCEL) cancel();
  else race(data);
}

function count(data, name) {
  const metric = data.metrics[name];
  return metric ? metric.values.count : 0;
}

export function handleSummary(data) {
  if (CANCEL) {
    const passed = data.metrics.checks ? data.metrics.checks.values.passes : 0;
    return { stdout: `cancel ${passed === 1 ? "ok" : "failed"}\n` };
  }
  const line = ["race_303", "race_409", "race_other"]
    .map((name) => `${name.slice(5)}=${count(data, name)}`)
    .join(" ");
  const out = { stdout: `race ${line}\n` };
  if (__ENV.ROW_JSON) {
    const post = trend(data, "race_post_ms");
    const row = emit({
      scenario: "race",
      p50: post.p50,
      p95: post.p95,
      p99: post.p99,
      throughput: null,
      peak: null,
      won: count(data, "race_303"),
      taken: count(data, "race_409"),
      other: count(data, "race_other"),
      error_rate: count(data, "race_other") / VUS,
    });
    out[__ENV.ROW_JSON] = row[__ENV.ROW_JSON];
  }
  return out;
}
