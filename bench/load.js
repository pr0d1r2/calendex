// Helpers shared by the load scenarios (bench:T3): the p95 budget, the
// trend stats every summary carries, and the one-line row each run writes
// for bench/bench.sh (`ROW_JSON`). No build branch (bench:C1).

// Peak throughput counts only offered rates whose p95 stays within this
// budget (bench:C5, D20). 200 ms = 4 x the fake Google's 50 ms bench
// latency, which every slot page and booking POST pays once (root V5).
export const BUDGET_MS = Number(__ENV.P95_BUDGET_MS || 200);

// A step only counts toward peak throughput when its errors stay at or
// under this share and k6 delivered at least this share of its rate.
export const MAX_ERROR_RATE = 0.01;
export const MIN_DELIVERED = 0.95;

export const TREND_STATS = ["min", "med", "avg", "p(90)", "p(95)", "p(99)", "max", "count"];

// Positive integers from a comma list (`"25,50"`), else the default.
export function numbers(text, fallback) {
  const list = String(text || "")
    .split(",")
    .map((s) => Number(s.trim()))
    .filter((n) => Number.isFinite(n) && n > 0);
  return list.length > 0 ? list : fallback;
}

// p50, p95, p99 and count of a trend in handleSummary data, in ms.
export function trend(data, name) {
  const metric = data.metrics[name];
  if (!metric || !metric.values || !metric.values.count) return { p50: null, p95: null, p99: null, count: 0 };
  const v = metric.values;
  return { p50: v.med, p95: v["p(95)"], p99: v["p(99)"], count: v.count };
}

export function count(data, name) {
  const metric = data.metrics[name];
  return metric && metric.values ? metric.values.count || 0 : 0;
}

// A slot page counts as served only as a 200 without this id. When the
// free/busy call fails, every build still answers 200, with slots that may
// include busy times and `<p id="google-notice">` (root V5; one id in every
// build, root V1). A status-only check counted those pages as passes
// (bench B4).
export const DEGRADED_MARK = 'id="google-notice"';

export function degraded(res) {
  return String(res.body || "").includes(DEGRADED_MARK);
}

export function slotPageOk(res) {
  return res.status === 200 && !degraded(res);
}

// A step passes when it kept p95 within the budget, errors within
// MAX_ERROR_RATE and delivery at MIN_DELIVERED (bench:C5): a step k6 could
// not deliver fails, whatever its latency.
export function stepPasses(s) {
  return (
    s.count > 0 &&
    s.p95 !== null &&
    s.p95 <= BUDGET_MS &&
    s.error_rate <= MAX_ERROR_RATE &&
    s.achieved >= MIN_DELIVERED * s.rate
  );
}

// The highest offered rate whose step passed; 0 when none did.
export function peakWithinBudget(steps) {
  let peak = 0;
  for (const s of steps) {
    if (stepPasses(s) && s.rate > peak) peak = s.rate;
  }
  return peak;
}

function round(n) {
  return n === null || n === undefined ? "-" : Math.round(n * 10) / 10;
}

// handleSummary result: one readable line on stdout and, with ROW_JSON,
// the row as JSON for bench/bench.sh.
export function emit(row) {
  const line = `${row.scenario} p50=${round(row.p50)} p95=${round(row.p95)} p99=${round(row.p99)} ms throughput=${round(row.throughput)}/s peak=${round(row.peak)}/s errors=${round(row.error_rate * 100)}%`;
  const out = { stdout: `${line}\n` };
  if (__ENV.ROW_JSON) out[__ENV.ROW_JSON] = JSON.stringify(row);
  return out;
}
