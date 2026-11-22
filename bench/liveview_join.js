// LiveView join (bench:T3, D32): Phoenix only, the one script allowed to
// know a build (bench:C1). Each VU does what a booker's browser does on the
// Phoenix slot page: the first HTTP render of `/intro-30?week=&tz=`, then
// the LiveView websocket `/live/websocket` and the `phx_join` of the page's
// LiveView, built from the render (`data-phx-session`, `data-phx-static`,
// the element id as topic `lv:<id>`, `<meta name="csrf-token">`, the
// session cookie). It records the join latency (send `phx_join` to its
// `phx_reply`) and keeps the socket open, heartbeat every 25 s, until all
// LV_VUS bookers are connected and LV_HOLD_S more seconds have passed, so
// bench/bench.sh can sample the BEAM's physical footprint with every booker
// connected and report memory per connected booker.
//
//   k6 run -e TARGET=http://localhost:3102 bench/liveview_join.js
//
// LV_VUS     connected bookers (200)
// LV_RAMP_S  seconds over which the bookers arrive (10)
// LV_HOLD_S  seconds every booker stays connected after the ramp (20)
// ROW_JSON   file for bench/bench.sh's row
import http from "k6/http";
import ws from "k6/ws";
import { sleep } from "k6";
import { parseHTML } from "k6/html";
import { Counter, Trend } from "k6/metrics";
import { contractWeek, TARGET } from "./contract/lib.js";
import { emit, numbers, TREND_STATS, trend } from "./load.js";

const VUS = numbers(__ENV.LV_VUS, [200])[0];
const RAMP_S = numbers(__ENV.LV_RAMP_S, [10])[0];
const HOLD_S = numbers(__ENV.LV_HOLD_S, [20])[0];
const PATH = `/intro-30?week=${contractWeek(Date.now())}&tz=${encodeURIComponent("Europe/Warsaw")}`;

const renderMs = new Trend("lv_render_ms", true);
const joinMs = new Trend("lv_join_ms", true);
const joined = new Counter("lv_joined");
const failed = new Counter("lv_failed");

export const options = {
  scenarios: {
    join: {
      executor: "per-vu-iterations",
      vus: VUS,
      iterations: 1,
      maxDuration: `${RAMP_S + HOLD_S + 60}s`,
    },
  },
  summaryTrendStats: TREND_STATS,
};

export function setup() {
  return { closeAt: Date.now() + (RAMP_S + HOLD_S) * 1000 + 2000 };
}

function cookieHeader() {
  const jar = http.cookieJar().cookiesForURL(TARGET);
  return Object.keys(jar)
    .map((name) => `${name}=${jar[name][0]}`)
    .join("; ");
}

export default function (data) {
  sleep(((__VU - 1) * RAMP_S) / VUS);
  const page = http.get(`${TARGET}${PATH}`, { redirects: 0, tags: { name: "slot page" } });
  renderMs.add(page.timings.duration);
  const doc = parseHTML(page.body || "");
  const view = doc.find("[data-phx-session]").first();
  const id = view.attr("id");
  const csrf = doc.find('meta[name="csrf-token"]').attr("content");
  if (page.status !== 200 || !id || !csrf) {
    failed.add(1);
    console.log(`unexpected=render status=${page.status}`);
    return;
  }
  const topic = `lv:${id}`;
  const url = `${TARGET.replace(/^http/, "ws")}/live/websocket?_csrf_token=${encodeURIComponent(csrf)}&vsn=2.0.0`;
  const params = { headers: { Cookie: cookieHeader(), Origin: TARGET }, tags: { name: "/live/websocket" } };
  let sentAt = 0;
  let ok = false;
  const res = ws.connect(url, params, (socket) => {
    socket.on("open", () => {
      sentAt = Date.now();
      socket.send(
        JSON.stringify([
          "1",
          "1",
          topic,
          "phx_join",
          {
            url: `${TARGET}${PATH}`,
            params: { _csrf_token: csrf, _mounts: 0 },
            session: view.attr("data-phx-session"),
            static: view.attr("data-phx-static") || null,
          },
        ]),
      );
    });
    socket.on("message", (raw) => {
      const [, ref, , event, payload] = JSON.parse(raw);
      if (ref !== "1" || event !== "phx_reply") return;
      joinMs.add(Date.now() - sentAt);
      ok = payload && payload.status === "ok";
      if (!ok) {
        console.log(`unexpected=join ${JSON.stringify(payload).slice(0, 200)}`);
        socket.close();
      }
    });
    socket.setInterval(() => socket.send(JSON.stringify([null, "hb", "phoenix", "heartbeat", {}])), 25000);
    socket.setTimeout(() => socket.close(), Math.max(data.closeAt - Date.now(), 1000));
  });
  if (ok) joined.add(1);
  else {
    failed.add(1);
    if (!res || res.status !== 101) console.log(`unexpected=ws status=${res ? res.status : "none"}`);
  }
}

export function handleSummary(data) {
  const join = trend(data, "lv_join_ms");
  const ok = data.metrics.lv_joined ? data.metrics.lv_joined.values.count : 0;
  return emit({
    scenario: "liveview_join",
    p50: join.p50,
    p95: join.p95,
    p99: join.p99,
    render_p95: trend(data, "lv_render_ms").p95,
    throughput: null,
    peak: null,
    vus: VUS,
    joined: ok,
    error_rate: VUS ? (VUS - ok) / VUS : 1,
  });
}
