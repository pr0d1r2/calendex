// Connects the build's Google calendar through the fake OAuth (bench:T6,
// root V5, root §I), so every bench run pays the real free/busy HTTP call.
// No build branch (bench:C1): it reads only `TARGET`, `MAILPIT` and
// `OWNER_EMAIL`. Run by `bench/connect-calendar.sh <build>`.
//
//   k6 run -e TARGET=http://localhost:3101 bench/connect_calendar.js
//
// Steps: POST /login for the owner, the magic link from any owner mail
// since (bench B1), GET /login/:token (303 /admin), GET
// /admin/calendar/connect (302 to the fake authorize), the authorize
// (302 to /oauth/callback), the callback (303 /admin/calendar), then
// `#calendar-status[data-connected="true"]` on /admin/calendar.
import http from "k6/http";
import { check, fail } from "k6";
import { parseHTML } from "k6/html";
import {
  formState,
  get,
  isRedirect,
  locationPath,
  magicLinkPath,
  magicLinksNow,
  mailTo,
  post,
  TARGET,
} from "./contract/lib.js";

const OWNER = __ENV.OWNER_EMAIL || "owner@example.com";

export const options = {
  scenarios: { connect: { executor: "per-vu-iterations", vus: 1, iterations: 1 } },
  thresholds: { checks: ["rate==1"] },
};

function step(res, name, ok) {
  if (!check(res, { [name]: ok })) fail(`${name}: status ${res.status} ${res.headers.Location || ""}`);
  return res;
}

export default function () {
  const since = Date.now();
  const loginPage = step(get("/login"), "GET /login → 200", (r) => r.status === 200);
  const seen = magicLinksNow(OWNER, since);
  const fresh = (l) => l !== null && !seen.has(l);
  step(post("/login", { email: OWNER }, formState(loginPage, "/login")), "POST /login answers", (r) => r.status < 400);
  const mail = mailTo(OWNER, since, 20, (m) => fresh(magicLinkPath(m)));
  const link = mail.map(magicLinkPath).find(fresh);
  if (!check(link, { "magic link mailed to owner (Mailpit)": (l) => !!l })) fail("no magic link in Mailpit");
  step(get(link), "magic link → 303 /admin", (r) => isRedirect(r) && locationPath(r) === "/admin");

  const connect = step(get("/admin/calendar/connect"), "connect → 302 fake authorize", (r) => isRedirect(r));
  const authorize = step(
    http.get(connect.headers.Location, { redirects: 0 }),
    "fake authorize → 302 callback",
    (r) => isRedirect(r) && locationPath(r).startsWith("/oauth/callback"),
  );
  step(
    get(locationPath(authorize)),
    "callback → 303 /admin/calendar",
    (r) => isRedirect(r) && locationPath(r) === "/admin/calendar",
  );
  const page = get("/admin/calendar");
  const connected = parseHTML(page.body || "").find("#calendar-status").attr("data-connected");
  step(page, `#calendar-status[data-connected="true"] at ${TARGET}`, () => connected === "true");
}

export function handleSummary(data) {
  const ok = data.metrics.checks && data.metrics.checks.values.fails === 0;
  return { stdout: `connect-calendar ${ok ? "ok" : "failed"}\n` };
}
